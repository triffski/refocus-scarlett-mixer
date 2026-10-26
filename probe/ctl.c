// Single-control get/set for the Focusrite Scarlett 6i6 Gen 1 (USB 1235:8012).
//
// Sends UAC2 CS_CUR requests, and CS_MEM requests except wValue 0x005a, so it
// can never issue the save-to-hardware command: anything set here is lost on
// power-cycle.
//
// Usage:
//   ctl get <unit> <control> <channel> [len]
//   ctl set <unit> <control> <channel> <value> [len]
//   ctl setdb <unit> <control> <channel> <dB>          (S16, 1/256 dB steps)
//   ctl memget <unit> <wValue> <len>
//   ctl memset <unit> <wValue> <byte>...
// Numbers accept 0x prefixes. len defaults to 2.
//
// Build: clang -Wall -O2 -framework IOKit -framework CoreFoundation ctl.c -o ctl

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define VID 0x1235
#define PID 0x8012

#define UAC2_CS_CUR 0x01
#define UAC2_CS_MEM 0x03
#define SAVE_WVALUE 0x005a
#define CTRL_INTF 0

static IOUSBDeviceInterface **dev;

static IOReturn request_kind(int dir, uint8_t breq, uint8_t unit, uint16_t wValue, void *buf,
			     uint16_t len, uint32_t *done)
{
	IOUSBDevRequestTO r = {
		.bmRequestType = USBmakebmRequestType(dir, kUSBClass, kUSBInterface),
		.bRequest = breq,
		.wValue = wValue,
		.wIndex = (uint16_t)((unit << 8) | CTRL_INTF),
		.wLength = len,
		.pData = buf,
		.noDataTimeout = 1000,
		.completionTimeout = 1000,
	};
	IOReturn kr = (*dev)->DeviceRequestTO(dev, &r);
	if (done)
		*done = r.wLenDone;
	return kr;
}

static IOReturn request(int dir, uint8_t unit, uint16_t wValue, void *buf, uint16_t len,
			uint32_t *done)
{
	return request_kind(dir, UAC2_CS_CUR, unit, wValue, buf, len, done);
}

static IOUSBDeviceInterface **open_device(void)
{
	CFMutableDictionaryRef match = IOServiceMatching(kIOUSBDeviceClassName);
	int vid = VID, pid = PID;
	CFDictionarySetValue(match, CFSTR(kUSBVendorID),
			     CFNumberCreate(NULL, kCFNumberIntType, &vid));
	CFDictionarySetValue(match, CFSTR(kUSBProductID),
			     CFNumberCreate(NULL, kCFNumberIntType, &pid));

	io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, match);
	if (!svc)
		return NULL;

	IOCFPlugInInterface **plug = NULL;
	SInt32 score;
	IOReturn kr = IOCreatePlugInInterfaceForService(svc, kIOUSBDeviceUserClientTypeID,
							kIOCFPlugInInterfaceID, &plug, &score);
	IOObjectRelease(svc);
	if (kr != kIOReturnSuccess || !plug) {
		fprintf(stderr, "plugin interface failed: 0x%x\n", kr);
		return NULL;
	}
	IOUSBDeviceInterface **d = NULL;
	(*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID),
				(LPVOID *)&d);
	(*plug)->Release(plug);
	return d;
}

static void usage(void)
{
	fprintf(stderr, "usage: ctl get <unit> <control> <channel> [len]\n"
			"       ctl set <unit> <control> <channel> <value> [len]\n"
			"       ctl setdb <unit> <control> <channel> <dB>\n"
			"       ctl memget <unit> <wValue> <len>\n"
			"       ctl memset <unit> <wValue> <byte>...\n");
	exit(2);
}

static int mem(int argc, char **argv)
{
	uint8_t unit = (uint8_t)strtol(argv[2], NULL, 0);
	uint16_t wValue = (uint16_t)strtol(argv[3], NULL, 0);
	uint8_t b[64] = {0};
	uint32_t done = 0;
	IOReturn kr;

	if (wValue == SAVE_WVALUE) {
		fprintf(stderr, "refusing wValue 0x005a (save to hardware)\n");
		return 2;
	}
	if (!strcmp(argv[1], "memget")) {
		uint16_t len = (uint16_t)strtol(argv[4], NULL, 0);
		if (len > sizeof b)
			usage();
		kr = request_kind(kUSBIn, UAC2_CS_MEM, unit, wValue, b, len, &done);
	} else {
		if (argc - 4 > (int)sizeof b)
			usage();
		for (int i = 4; i < argc; i++)
			b[done++] = (uint8_t)strtol(argv[i], NULL, 0);
		kr = request_kind(kUSBOut, UAC2_CS_MEM, unit, wValue, b, (uint16_t)done, &done);
	}
	if (kr != kIOReturnSuccess) {
		fprintf(stderr, "%s failed: 0x%x\n", argv[1], kr);
		return 1;
	}
	printf("%s unit 0x%02x wValue 0x%04x: %u bytes:", argv[1], unit, wValue, done);
	for (uint32_t i = 0; i < done; i++)
		printf(" %02x", b[i]);
	printf("\n");
	return 0;
}

int main(int argc, char **argv)
{
	if (argc < 5)
		usage();
	const char *cmd = argv[1];
	if (!strcmp(cmd, "memget") || !strcmp(cmd, "memset")) {
		dev = open_device();
		if (!dev) {
			fprintf(stderr, "Scarlett 6i6 (1235:8012) not found\n");
			return 1;
		}
		int rc = mem(argc, argv);
		(*dev)->Release(dev);
		return rc;
	}
	uint8_t unit = (uint8_t)strtol(argv[2], NULL, 0);
	uint8_t control = (uint8_t)strtol(argv[3], NULL, 0);
	uint8_t ch = (uint8_t)strtol(argv[4], NULL, 0);
	uint16_t wValue = (uint16_t)((control << 8) | ch);
	uint8_t b[4] = {0};
	uint32_t done = 0;
	uint16_t len = 2;
	IOReturn kr;

	dev = open_device();
	if (!dev) {
		fprintf(stderr, "Scarlett 6i6 (1235:8012) not found\n");
		return 1;
	}

	if (!strcmp(cmd, "get")) {
		if (argc > 5)
			len = (uint16_t)strtol(argv[5], NULL, 0);
		if (len > sizeof b)
			usage();
		kr = request(kUSBIn, unit, wValue, b, len, &done);
		if (kr != kIOReturnSuccess) {
			fprintf(stderr, "get failed: 0x%x\n", kr);
			return 1;
		}
		printf("unit 0x%02x wValue 0x%04x: %u bytes:", unit, wValue, done);
		for (uint32_t i = 0; i < done; i++)
			printf(" %02x", b[i]);
		if (done == 2)
			printf("  (s16 %d = %.2f dB)", (int16_t)(b[0] | b[1] << 8),
			       (int16_t)(b[0] | b[1] << 8) / 256.0);
		printf("\n");
	} else if (!strcmp(cmd, "set") || !strcmp(cmd, "setdb")) {
		if (argc < 6)
			usage();
		long v;
		if (!strcmp(cmd, "setdb")) {
			double db = strtod(argv[5], NULL);
			if (db < -128 || db > 6) {
				fprintf(stderr, "dB out of range (-128..6)\n");
				return 2;
			}
			v = (long)(db * 256);
		} else {
			v = strtol(argv[5], NULL, 0);
			if (argc > 6)
				len = (uint16_t)strtol(argv[6], NULL, 0);
		}
		if (len > sizeof b)
			usage();
		for (int i = 0; i < len; i++)
			b[i] = (uint8_t)(v >> (8 * i));
		kr = request(kUSBOut, unit, wValue, b, len, &done);
		if (kr != kIOReturnSuccess) {
			fprintf(stderr, "set failed: 0x%x\n", kr);
			return 1;
		}
		printf("set unit 0x%02x wValue 0x%04x = %ld (%u bytes sent)\n", unit, wValue,
		       v, done);
	} else {
		usage();
	}

	(*dev)->Release(dev);
	return 0;
}

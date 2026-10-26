// Read-only probe for the Focusrite Scarlett 6i6 Gen 1 (USB 1235:8012).
//
// Issues UAC2 class GET requests on the control interface, following the
// protocol documented in Linux sound/usb/mixer_scarlett.c. Never writes.
//
// Build: clang -Wall -O2 -framework IOKit -framework CoreFoundation probe.c -o probe

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdio.h>
#include <string.h>

#define VID 0x1235
#define PID 0x8012

#define UAC2_CS_CUR 0x01
#define UAC2_CS_MEM 0x03
#define CTRL_INTF 0

static IOUSBDeviceInterface **dev;

// GET request: class, interface recipient, device-to-host.
static int get(uint8_t req, uint8_t unit, uint16_t wValue, void *buf, uint16_t len)
{
	IOUSBDevRequestTO r = {
		.bmRequestType = USBmakebmRequestType(kUSBIn, kUSBClass, kUSBInterface),
		.bRequest = req,
		.wValue = wValue,
		.wIndex = (uint16_t)((unit << 8) | CTRL_INTF),
		.wLength = len,
		.pData = buf,
		.noDataTimeout = 1000,
		.completionTimeout = 1000,
	};
	IOReturn kr = (*dev)->DeviceRequestTO(dev, &r);
	if (kr != kIOReturnSuccess)
		return -(int)(kr & 0x3fff);
	return (int)r.wLenDone;
}

static int get_s16(uint8_t unit, uint8_t control, uint8_t ch, int *out)
{
	uint8_t b[2] = {0};
	int n = get(UAC2_CS_CUR, unit, (uint16_t)((control << 8) | ch), b, 2);
	if (n < 0)
		return n;
	*out = (n == 1) ? b[0] : (int16_t)(b[0] | (b[1] << 8));
	return n;
}

// Source names for the 6i6 routing enums (value = item + start, start = -1).
static const char *src_name(int v, char *buf, size_t sz)
{
	if (v < 0)
		snprintf(buf, sz, "Off");
	else if (v < 12)
		snprintf(buf, sz, "PCM %d", v + 1);
	else if (v < 16)
		snprintf(buf, sz, "Analog %d", v - 11);
	else if (v < 18)
		snprintf(buf, sz, "SPDIF %d", v - 15);
	else
		snprintf(buf, sz, "Mix %c", 'A' + v - 18);
	return buf;
}

static void show_s16(const char *label, uint8_t unit, uint8_t control, uint8_t ch)
{
	int v, n = get_s16(unit, control, ch, &v);
	if (n < 0)
		printf("  %-28s unit 0x%02x wValue 0x%04x  ERROR 0x%x\n", label, unit,
		       (control << 8) | ch, -n);
	else
		printf("  %-28s = %6d  (raw, %d bytes)\n", label, v, n);
}

static void show_gain(const char *label, uint8_t unit, uint8_t control, uint8_t ch)
{
	int v, n = get_s16(unit, control, ch, &v);
	if (n < 0)
		printf("  %-28s ERROR 0x%x\n", label, -n);
	else
		printf("  %-28s = %7.2f dB  (raw %d)\n", label, v / 256.0, v);
}

static void show_route(const char *label, uint8_t unit, uint8_t control, uint8_t ch)
{
	char nm[32];
	int v, n = get_s16(unit, control, ch, &v);
	if (n < 0)
		printf("  %-28s ERROR 0x%x\n", label, -n);
	else
		printf("  %-28s = %-10s (raw %d)\n", label, src_name(v, nm, sizeof nm), v);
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

int main(void)
{
	dev = open_device();
	if (!dev) {
		fprintf(stderr, "Scarlett 6i6 (1235:8012) not found\n");
		return 1;
	}

	// Opening is expected to fail (AppleUSBAudio / MIDIServer hold it);
	// control requests should still work on an unopened device.
	IOReturn kr = (*dev)->USBDeviceOpen(dev);
	printf("USBDeviceOpen: 0x%x (%s)\n\n", kr,
	       kr == kIOReturnSuccess ? "opened" : "not exclusive, continuing");

	char lbl[64];
	uint8_t b[4] = {0};
	int n;

	printf("Clock\n");
	n = get(UAC2_CS_CUR, 0x28, 0x0100, b, 1);
	printf("  %-28s = %s\n", "Clock source",
	       n < 0 ? "ERROR" : b[0] == 1 ? "Internal" : b[0] == 2 ? "SPDIF" : "ADAT/?");
	memset(b, 0, 4);
	n = get(UAC2_CS_CUR, 0x29, 0x0100, b, 4);
	if (n < 0)
		printf("  %-28s ERROR 0x%x\n", "Sample rate", -n);
	else
		printf("  %-28s = %u Hz\n", "Sample rate",
		       b[0] | b[1] << 8 | b[2] << 16 | (uint32_t)b[3] << 24);
	memset(b, 0, 4);
	n = get(UAC2_CS_MEM, 0x3c, 0x0002, b, 1);
	printf("  %-28s = %s\n", "Sync", n < 0 ? "ERROR" : b[0] ? "Locked" : "No lock");

	printf("\nInputs\n");
	for (int i = 1; i <= 2; i++) {
		snprintf(lbl, sizeof lbl, "In %d impedance (0=Line)", i);
		show_s16(lbl, 0x01, 0x09, i);
		snprintf(lbl, sizeof lbl, "In %d pad (1=-10dB)", i);
		show_s16(lbl, 0x01, 0x0b, i);
	}
	for (int i = 3; i <= 4; i++) {
		snprintf(lbl, sizeof lbl, "In %d gain (0=Lo)", i);
		show_s16(lbl, 0x01, 0x08, i);
	}

	printf("\nOutputs\n");
	show_s16("Master mute (all)", 0x0a, 0x01, 0);
	show_gain("Master volume (all)", 0x0a, 0x02, 0);
	const char *outs[] = {"Monitor", "Headphone", "SPDIF"};
	for (int o = 0; o < 3; o++) {
		for (int c = 0; c < 2; c++) {
			int ch = 2 * o + c;
			snprintf(lbl, sizeof lbl, "%s %c mute", outs[o], c ? 'R' : 'L');
			show_s16(lbl, 0x0a, 0x01, ch + 1);
			snprintf(lbl, sizeof lbl, "%s %c volume", outs[o], c ? 'R' : 'L');
			show_gain(lbl, 0x0a, 0x02, ch + 1);
			snprintf(lbl, sizeof lbl, "%s %c source", outs[o], c ? 'R' : 'L');
			show_route(lbl, 0x33, 0x00, ch);
		}
	}

	printf("\nCapture routing (to computer)\n");
	for (int i = 0; i < 6; i++) {
		snprintf(lbl, sizeof lbl, "Capture %d source", i + 1);
		show_route(lbl, 0x34, 0x00, i);
	}

	printf("\nMixer matrix (non-silent gains only)\n");
	for (int i = 0; i < 18; i++) {
		char nm[32];
		int src;
		if (get_s16(0x32, 0x06, i, &src) < 0) {
			printf("  Matrix %02d input route ERROR\n", i + 1);
			continue;
		}
		for (int o = 0; o < 8; o++) {
			int g;
			if (get_s16(0x3c, 0x00, (i << 3) | o, &g) < 0) {
				printf("  Matrix %02d -> Mix %c ERROR\n", i + 1, 'A' + o);
				continue;
			}
			if (g > -128 * 256)
				printf("  In %02d (%-9s) -> Mix %c = %7.2f dB\n", i + 1,
				       src_name(src, nm, sizeof nm), 'A' + o, g / 256.0);
		}
	}

	if (kr == kIOReturnSuccess)
		(*dev)->USBDeviceClose(dev);
	(*dev)->Release(dev);
	return 0;
}

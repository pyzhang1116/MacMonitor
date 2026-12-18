// NVMe SMART + Identify 全字段读取（内置 / 外置 NVMe 固态盘通用）
//
// 关键点：
//   1) IONVMeSMARTLib 插件要创建在「块设备」节点上（IOEmbeddedNVMeBlockDevice /
//      IONVMeBlockStorageDevice），不是控制器 IONVMeController；
//   2) 不需要 IOServiceOpen，插件内部会用 type=12 自己打开 IONVMeSMARTUserClient；
//   3) 普通用户权限即可读取，不需要 root。
//
// 编译：clang -O2 -framework IOKit -framework CoreFoundation Tools/smartinfo.c -o Resources/macmonitor-smartinfo
#include <stdio.h>
#include <string.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>

static void trimSpaces(char *s, int n) {
    s[n] = 0;
    for (int i = n - 1; i >= 0 && (s[i] == ' ' || s[i] == 0); i--) s[i] = 0;
}

static void propString(io_service_t svc, CFStringRef key, char *out, size_t n) {
    out[0] = 0;
    CFTypeRef v = IORegistryEntryCreateCFProperty(svc, key, kCFAllocatorDefault, 0);
    if (v && CFGetTypeID(v) == CFStringGetTypeID())
        CFStringGetCString(v, out, n, kCFStringEncodingUTF8);
    if (v) CFRelease(v);
}

// 从 Device Characteristics 字典里取字符串
static void charString(io_service_t svc, CFStringRef key, char *out, size_t n) {
    out[0] = 0;
    CFTypeRef dc = IORegistryEntryCreateCFProperty(svc, CFSTR("Device Characteristics"),
                                                   kCFAllocatorDefault, 0);
    if (dc && CFGetTypeID(dc) == CFDictionaryGetTypeID()) {
        CFTypeRef v = CFDictionaryGetValue(dc, key);
        if (v && CFGetTypeID(v) == CFStringGetTypeID())
            CFStringGetCString(v, out, n, kCFStringEncodingUTF8);
    }
    if (dc) CFRelease(dc);
}

int main(void) {
    io_iterator_t iter = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,
                                     IOServiceMatching("IOBlockStorageDevice"),
                                     &iter) != KERN_SUCCESS)
        return 1;

    io_service_t svc;
    while ((svc = IOIteratorNext(iter))) {
        io_name_t cls;
        IOObjectGetClass(svc, cls);
        if (!strstr(cls, "NVMe")) { IOObjectRelease(svc); continue; }
        int isInternal = strstr(cls, "Embedded") != NULL;

        char serial[128] = "", model[128] = "", fwRev[64] = "";
        char nvmeRev[32] = "", iface[64] = "", location[64] = "";
        charString(svc, CFSTR("Serial Number"), serial, sizeof serial);
        charString(svc, CFSTR("Product Name"), model, sizeof model);
        charString(svc, CFSTR("Product Revision Level"), fwRev, sizeof fwRev);

        io_registry_entry_t parent = 0;
        if (IORegistryEntryGetParentEntry(svc, kIOServicePlane, &parent) == KERN_SUCCESS) {
            if (!serial[0]) propString(parent, CFSTR("Serial Number"), serial, sizeof serial);
            if (!model[0]) propString(parent, CFSTR("Model Number"), model, sizeof model);
            if (!fwRev[0]) propString(parent, CFSTR("Firmware Revision"), fwRev, sizeof fwRev);
            propString(parent, CFSTR("NVMe Revision Supported"), nvmeRev, sizeof nvmeRev);
            propString(parent, CFSTR("Physical Interconnect"), iface, sizeof iface);
            propString(parent, CFSTR("Physical Interconnect Location"), location, sizeof location);
            IOObjectRelease(parent);
        }
        if (!serial[0]) propString(svc, CFSTR("Serial Number"), serial, sizeof serial);
        if (!model[0]) propString(svc, CFSTR("Model Number"), model, sizeof model);

        IOCFPlugInInterface **plugin = NULL;
        IONVMeSMARTInterface **smart = NULL;
        SInt32 score = 0;
        IOReturn rr = kIOReturnError;

        kern_return_t crc = IOCreatePlugInInterfaceForService(svc, kIONVMeSMARTUserClientTypeID,
                                                              kIOCFPlugInInterfaceID, &plugin, &score);
        if (crc == KERN_SUCCESS && plugin) {
            if ((*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID),
                                          (LPVOID *)&smart) == S_OK && smart) {
                static NVMeSMARTData d;
                static NVMeIdentifyControllerStruct c;
                static NVMeIdentifyNamespaceStruct ns;
                memset(&d, 0, sizeof d);
                memset(&c, 0, sizeof c);
                memset(&ns, 0, sizeof ns);

                rr = (*smart)->SMARTReadData(smart, &d);
                if (rr == kIOReturnSuccess) {
                    // Identify Controller / Namespace 是加分项，失败不影响主体
                    IOReturn rc = (*smart)->GetIdentifyData(smart, &c, 0);
                    IOReturn rn = (*smart)->GetIdentifyData(smart, &ns, 1);
                    if (rc != kIOReturnSuccess) memset(&c, 0, sizeof c);
                    if (rn != kIOReturnSuccess) memset(&ns, 0, sizeof ns);

                    unsigned lbaShift = 0;
                    if (rn == kIOReturnSuccess) {
                        unsigned idx = ns.FORMATTED_LBA_SIZE & 0x0f;
                        lbaShift = ns.LBA_FORMATS[idx].LBA_DATA_SIZE;
                    }
                    unsigned long long lbaSize = lbaShift ? (1ULL << lbaShift) : 0;
                    unsigned long long nsCap = lbaSize ? ns.NAMESPACE_SIZE * lbaSize : 0;
                    unsigned long long nsUsed = lbaSize ? ns.NAMESPACE_UTILIZATION * lbaSize : 0;

                    char mn[64] = "", sn[40] = "", fr[24] = "";
                    memcpy(mn, c.MODEL_NUMBER, 40); trimSpaces(mn, 40);
                    memcpy(sn, c.SERIAL_NUMBER, 20); trimSpaces(sn, 20);
                    memcpy(fr, c.FW_REVISION, 8); trimSpaces(fr, 8);
                    if (!model[0] && mn[0]) snprintf(model, sizeof model, "%s", mn);
                    if (!fwRev[0] && fr[0]) snprintf(fwRev, sizeof fwRev, "%s", fr);

                    printf("serial=%s\tmodel=%s\tfw=%s\tnvme=%s\tiface=%s\tlocation=%s\tinternal=%d\t"
                           "vid=%u\tssvid=%u\toacs=%u\tnpss=%u\tnn=%u\telpe=%u\tmdts=%u\t"
                           "maxw=%.2f\tlba=%llu\tnscap=%llu\tnsused=%llu\t"
                           "temp=%.1f\tused=%u\tspare=%u\tspare_th=%u\tcritical=%u\t"
                           "hours=%llu\tcycles=%llu\twritten=%llu\tread=%llu\t"
                           "rcmd=%llu\twcmd=%llu\tbusy=%llu\tmedia=%llu\tunsafe=%llu\terrlog=%llu\t"
                           "status=0\n",
                           serial, model, fwRev, nvmeRev, iface, location, isInternal,
                           c.PCI_VID, c.PCI_SSVID, c.OPTIONAL_ADMIN_COMMAND_SUPPORT,
                           c.NUM_OF_POWER_STATE_SUPPORT, c.NUM_OF_NAMESPACES,
                           c.ERROR_LOG_PAGE_ENTRIES, c.MAX_DATA_TRANSFER_SIZE,
                           c.POWER_STATE_DESCRIPTORS[0].MAXIMUM_POWER * 0.01,
                           lbaSize, nsCap, nsUsed,
                           (double)d.TEMPERATURE - 273.15,
                           d.PERCENTAGE_USED, d.AVAILABLE_SPARE, d.AVAILABLE_SPARE_THRESHOLD,
                           d.CRITICAL_WARNING,
                           (unsigned long long)d.POWER_ON_HOURS[0],
                           (unsigned long long)d.POWER_CYCLES[0],
                           (unsigned long long)d.DATA_UNITS_WRITTEN[0] * 512000ULL,
                           (unsigned long long)d.DATA_UNITS_READ[0] * 512000ULL,
                           (unsigned long long)d.HOST_READ_COMMANDS[0],
                           (unsigned long long)d.HOST_WRITE_COMMANDS[0],
                           (unsigned long long)d.CONTROLLER_BUSY_TIME[0],
                           (unsigned long long)d.MEDIA_ERRORS[0],
                           (unsigned long long)d.UNSAFE_SHUTDOWNS[0],
                           (unsigned long long)d.NUM_ERROR_INFO_LOG_ENTRIES[0]);
                }
                (*smart)->Release(smart);
            }
            (*plugin)->Release(plugin);
        }
        if (rr != kIOReturnSuccess) {
            printf("serial=%s\tmodel=%s\tfw=%s\tiface=%s\tinternal=%d\ttemp=0\tstatus=%d\n",
                   serial, model, fwRev, iface, isInternal, (int)rr);
        }
        IOObjectRelease(svc);
    }
    IOObjectRelease(iter);
    return 0;
}

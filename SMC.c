#include "SMC.h"
#include <IOKit/IOKitLib.h>
#include <string.h>

// Intel AppleSMC selector 2, 80-byte request and response.
typedef struct {
    uint32_t key;
    uint8_t version[8];
    uint32_t limits[4];
    uint32_t size, type;
    uint8_t attributes, padding[3], result, status, command;
    uint32_t index;
    uint8_t data[32];
} Packet;
_Static_assert(sizeof(Packet)==80, "AppleSMC ABI");
static io_connect_t port;

int smcOpen(void) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return -1;
    int result = IOServiceOpen(service, mach_task_self(), 0, &port);
    IOObjectRelease(service);
    return result;
}

static int call(Packet input, Packet *output) {
    size_t length = sizeof(*output);
    return IOConnectCallStructMethod(port, 2, &input, sizeof(input), output, &length)
        || length != sizeof(*output) || output->result;
}

uint32_t smcIndex(int index) {
    Packet output;
    return call((Packet){.command=8,.index=index}, &output) ? 0 : output.key;
}

int smcRead(uint32_t key, uint32_t type) {
    Packet info, output;
    if (call((Packet){.key=key,.command=9}, &info) || info.type != type ||
        info.size != (type == 'ui8 ' ? 1 : type == 'ui32' ? 4 : 2)) return INT32_MIN;
    if (call((Packet){.key=key,.command=5,.size=info.size}, &output)) return INT32_MIN;
    uint32_t value = 0;
    for (int i=0;i<info.size;i++) value = value*256 + output.data[i];
    return type == 'sp78' ? (int16_t)value : (int)value;
}

int smcWrite(uint32_t key, int value) {
    Packet output;
    return call((Packet){.key=key,.command=6,.size=2,
        .data={value>>8,value&255}}, &output);
}

#ifdef PROBE
#include <stdio.h>
int main(void) {
    int error = smcOpen();
    if (error) {printf("open %x\n",error); return 1;}
    int count = smcRead('#KEY','ui32');
    printf("keys %d fans %d mode %d\n",count,smcRead('FNum','ui8 '),smcRead('FS! ','ui16'));
    for (int i=0;i<count && i<4096;i++) {
        uint32_t key = smcIndex(i);
        if (key>>24=='T' || key>>24=='F') {
            int raw = smcRead(key,key>>24=='T'?'sp78':'fpe2');
            if (raw!=INT32_MIN) printf("%c%c%c%c %.2f\n",key>>24,key>>16,key>>8,key,raw/(key>>24=='T'?256.:4.));
        }
    }
}
#endif

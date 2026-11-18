#include <stddef.h>
#include <stdint.h>

typedef enum {
  SigmaUsbSuccess = 0,
  SigmaUsbNotFound,
  SigmaUsbMultipleDevices,
  SigmaUsbUnavailable,
  SigmaUsbNoResponse,
  SigmaUsbInvalidResponse,
  SigmaUsbRejected,
  SigmaUsbDriveActive,
  SigmaUsbValueChanged,
  SigmaUsbUnverifiedWrite
} SigmaUsbResult;

// Model string and raw feedback speed, alarm, status, and reference speed.
SigmaUsbResult SigmaUsbReadSnapshot(uint8_t station, char model[17], uint16_t words[4]);

#define SIGMA_USB_PARAMETER_COUNT 292

typedef struct {
  uint16_t number;
  uint32_t raw;
  uint8_t size;
  uint8_t available;
} SigmaUsbParameter;

SigmaUsbResult SigmaUsbReadParameters(
    uint8_t station, char model[17], SigmaUsbParameter parameters[SIGMA_USB_PARAMETER_COUNT]);


// The parameter and value must be covered by the model-specific write rules.
SigmaUsbResult SigmaUsbWriteParameter(
    uint8_t station, uint16_t number, uint16_t expected, uint16_t value);

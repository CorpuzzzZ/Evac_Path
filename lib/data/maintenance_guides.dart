// Safe guided checklists and wiring facts for maintenance.
//
// Wiring comes from /layout (connection details sent by evac_sim.py) plus pins
// that are fixed in evac_sim.py / the recorded build notes:
//   I2C bus: SDA GPIO21, SCL GPIO22 (I2C(0, sda=21, scl=22, 100 kHz))
//   VL53L0X, MPU6050, multiplexers, DS18B20: 3.3 V rail + GND rail
//   MQ-2: 5 V heater supply, AO through a resistor divider to GPIO34 / GPIO35
//   (divider ratio: evac_sim.py multiplies by 2 = 10k/10k, but the build notes
//   say 10k/20k - shown as /layout sends it, otherwise not recorded)
//   DS18B20: shared 1-Wire data on GPIO4; T1 = first ROM in sorted order
//   TCA9548A 0x70 (A0-A2 to GND), PCA9548A 0x71 (A0 to 3.3 V)
// Anything not known (wire colours, reset pin wiring, pull-up value) is shown
// as "Not recorded" - never guessed.

import '../models/sensor_health.dart';

const notRecorded = 'Not recorded';

/// One checklist line. [safety] steps are about power / emergencies.
class GuideStep {
  final String text;
  final bool safety;
  const GuideStep(this.text, {this.safety = false});
}

const _noEmergency = GuideStep(
  'Confirm there is no active emergency. If the alarm sounds, stop and follow the Live Map.',
  safety: true,
);
const _powerOff = GuideStep(
  'Switch the model off before moving any power or signal wire. Never connect the laptop USB '
  'and the XL4005 5 V supply to the ESP32 at the same time.',
  safety: true,
);

List<GuideStep> checklistFor(String type, {String connection = ''}) => switch (type) {
  'vl53l0x' => [
    _noEmergency,
    _powerOff,
    const GuideStep('Inspect the sensor: position, header pins and any visible damage.'),
    const GuideStep('Reseat VIN, GND, SDA and SCL at both ends (sensor and multiplexer).'),
    GuideStep('Check the multiplexer and channel match the sensor data${connection.isEmpty ? '' : ': $connection'}.'),
    const GuideStep('Replace suspect jumpers one at a time, so you know which one was faulty.'),
    const GuideStep(
      'Still failing? Swap in a known-good sensor, or test this sensor on a known-good channel, '
      'to tell a sensor fault from a wire or channel fault.',
    ),
    const GuideStep('Restore power safely (one supply only), then verify below.', safety: true),
  ],
  'ds18b20' => [
    _noEmergency,
    _powerOff,
    const GuideStep('Inspect the connector and the module for damage or a loose lead.'),
    const GuideStep('Check 3.3 V, GND and data (GPIO4, shared by both heat sensors) and the module and its pull-up.'),
    const GuideStep('Reseat or replace the leads.'),
    const GuideStep(
      'Swap or replace the sensor if it still fails. Note: one 85.0 °C reading only means the '
      'reading was not finished - it is not proof of fire or of a broken sensor.',
    ),
    const GuideStep('Restore power safely (one supply only), then verify below.', safety: true),
  ],
  'mq2' => [
    _noEmergency,
    const GuideStep('Allow the heater to warm up (about a minute after power-on) before judging it.'),
    const GuideStep('Inspect the module for damage, a loose header or a bent sensor can.'),
    _powerOff,
    const GuideStep('Check the 5 V heater supply, GND, the analog output (AO) and the resistor divider connections.'),
    const GuideStep('Reseat or replace the leads.'),
    const GuideStep(
      'Restore power, wait for warm-up, then verify that the reading is no longer stuck at an '
      'electrical limit. (An unusual analog value alone does not prove the sensor is broken.)',
      safety: true,
    ),
  ],
  'mpu6050' => [
    _noEmergency,
    _powerOff,
    const GuideStep('Inspect the mounting: the module must be firmly fixed to the model.'),
    const GuideStep('Check 3.3 V, GND, SDA (GPIO21), SCL (GPIO22) and the address (0x68, AD0 to GND).'),
    const GuideStep('Reseat or replace the leads.'),
    const GuideStep('Restore power safely (one supply only).', safety: true),
    const GuideStep(
      'Only when the model is safe to move: give it a gentle tap and check that movement is '
      'detected, then let it rest. Then verify below.',
    ),
  ],
  _ => [
    // multiplexer
    _noEmergency,
    _powerOff,
    const GuideStep('Check the multiplexer power (3.3 V) and GND.'),
    const GuideStep('Check SDA (GPIO21) and SCL (GPIO22) to the ESP32.'),
    const GuideStep('Check the address pins (TCA9548A 0x70: A0-A2 to GND · PCA9548A 0x71: A0 to 3.3 V).'),
    const GuideStep('Check the RESET pin (its wiring is not recorded in the project notes).'),
    const GuideStep('Check the downstream connectors to each sensor channel.'),
    const GuideStep('Restore power safely, then verify the device and the sensors behind it.', safety: true),
  ],
};

/// A wiring fact; [recorded] false = shown as not recorded.
class WireRow {
  final String label;
  final String value;
  const WireRow(this.label, this.value);
  bool get recorded => value != notRecorded;
}

const _muxName = {'TCA': 'TCA9548A', 'PCA': 'PCA9548A'};

/// One-line summary, e.g. "TCA9548A 0x70 · CH5 · SD5/SC5 · VIN 3.3 V · GND".
String connectionSummary(SensorInfo s) {
  final c = s.connection;
  switch (s.type) {
    case 'vl53l0x':
      final mux = c['mux'], ch = c['channel'];
      if (mux == null || ch == null) return notRecorded;
      return '${_muxName[mux] ?? mux} ${c['muxAddress'] ?? ''} · CH$ch · SD$ch/SC$ch · VIN 3.3 V · GND';
    case 'mq2':
      return c['gpio'] == null ? notRecorded : 'AO → divider → GPIO${c['gpio']} · VCC 5 V · GND';
    case 'ds18b20':
      return c['gpio'] == null ? notRecorded : 'Data GPIO${c['gpio']} (1-Wire) · VCC 3.3 V · GND';
    case 'mpu6050':
      return 'I2C ${c['address'] ?? '0x68'} · SDA GPIO21 · SCL GPIO22 · VCC 3.3 V · GND';
  }
  return notRecorded;
}

List<WireRow> wiringFor(SensorInfo s) {
  final c = s.connection;
  switch (s.type) {
    case 'vl53l0x':
      final ch = c['channel'];
      return [
        WireRow(
          'Multiplexer',
          c['mux'] == null ? notRecorded : '${_muxName[c['mux']] ?? c['mux']} at ${c['muxAddress']}',
        ),
        WireRow('Channel', ch == null ? notRecorded : 'CH$ch (SD$ch / SC$ch)'),
        WireRow('Sensor address', '${c['address'] ?? '0x29'}'),
        const WireRow('VIN', '3.3 V rail'),
        const WireRow('GND', 'GND rail'),
        const WireRow('Multiplexer to ESP32', 'SDA GPIO21 · SCL GPIO22'),
        const WireRow('Wire colours', notRecorded),
      ];
    case 'mq2':
      return [
        WireRow('Analog out (AO)', c['gpio'] == null ? notRecorded : 'GPIO${c['gpio']} through a resistor divider'),
        WireRow('Divider ratio', c['divider'] is String ? c['divider'] as String : notRecorded),
        const WireRow('VCC (heater)', '5 V'),
        const WireRow('GND', 'GND'),
        const WireRow('Digital out (DO)', 'Not used by the program'),
        const WireRow('Wire colours', notRecorded),
      ];
    case 'ds18b20':
      return [
        WireRow('Data', c['gpio'] == null ? notRecorded : 'GPIO${c['gpio']} (1-Wire, shared by T1 and T2)'),
        WireRow(
          'Which sensor',
          s.id == 'T1' ? 'T1 = first ROM ID in sorted order' : 'T2 = second ROM ID in sorted order',
        ),
        const WireRow('VCC', '3.3 V'),
        const WireRow('GND', 'GND'),
        const WireRow('Pull-up', notRecorded),
        const WireRow('Wire colours', notRecorded),
      ];
    case 'mpu6050':
      return [
        WireRow('I2C address', '${c['address'] ?? '0x68'} (AD0 to GND)'),
        const WireRow('SDA / SCL', 'GPIO21 / GPIO22 (main bus, no multiplexer)'),
        const WireRow('VCC', '3.3 V'),
        const WireRow('GND', 'GND'),
        const WireRow('Wire colours', notRecorded),
      ];
  }
  return const [WireRow('Connection', notRecorded)];
}

List<WireRow> deviceWiring(DeviceInfo d) => [
  WireRow('Chip', '${d.name} at ${d.address}'),
  WireRow('Address pins', switch (d.id) {
    'TCA' => 'A0, A1, A2 to GND (0x70)',
    'PCA' => 'A0 to 3.3 V (0x71)',
    _ => notRecorded,
  }),
  const WireRow('VIN', '3.3 V rail'),
  const WireRow('GND', 'GND rail'),
  const WireRow('SDA / SCL', 'GPIO21 / GPIO22'),
  const WireRow('RESET', notRecorded),
  WireRow(
    'Channels',
    d.sensors.isEmpty ? notRecorded : [for (var i = 0; i < d.sensors.length; i++) 'CH$i ${d.sensors[i]}'].join(' · '),
  ),
  const WireRow('Wire colours', notRecorded),
];

const typeName = {
  'vl53l0x': 'VL53L0X distance sensor',
  'mq2': 'MQ-2 smoke / gas sensor',
  'ds18b20': 'DS18B20 temperature sensor',
  'mpu6050': 'MPU6050 motion sensor',
  'multiplexer': 'I2C multiplexer',
};

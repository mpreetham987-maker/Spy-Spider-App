/*
  SPY SPIDER - MAIN ESP32 FIRMWARE
  Hardware: classic ESP32 DevKit + PCA9685 at 0x40 + 8 servos
  App protocol: F, B, L, R, FL, FR, BL, BR, X, S1:90 ... S8:90, P:STAND, etc.
  Bluetooth Low Energy device name: SPY-SPIDER (Nordic UART service)
  Bluetooth stack: NimBLE-Arduino 2.6.0 (BLE-only)
*/

#include <Arduino.h>
#include <Wire.h>
#include <Adafruit_PWMServoDriver.h>
#include <NimBLEDevice.h>

// Nordic UART-style BLE service. The Flutter app uses these same UUIDs.
#define SPIDER_SERVICE_UUID "6e400001-b5a3-f393-e0a9-e50e24dcca9e"
#define SPIDER_RX_UUID      "6e400002-b5a3-f393-e0a9-e50e24dcca9e" // phone writes here
#define SPIDER_TX_UUID      "6e400003-b5a3-f393-e0a9-e50e24dcca9e" // ESP32 notifies here

NimBLECharacteristic *txCharacteristic = nullptr;
NimBLEAdvertising *spiderAdvertising = nullptr;
volatile bool bleClientConnected = false;
bool wasConnected = false;
unsigned long lastTelemetryAt = 0;
String rxLine;
void handleCommand(String cmd);

class SpiderServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer *server, NimBLEConnInfo &connInfo) override {
    bleClientConnected = true;
    // Ask for a low-latency 15-30 ms connection interval while controlling.
    server->updateConnParams(connInfo.getConnHandle(), 12, 24, 0, 200);
  }

  void onDisconnect(NimBLEServer *server, NimBLEConnInfo &connInfo, int reason) override {
    bleClientConnected = false;
  }
};

void sendStatus(const String &message) {
  if (!txCharacteristic || !bleClientConnected) return;
  txCharacteristic->setValue(message.c_str());
  txCharacteristic->notify();
}

class SpiderRxCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *characteristic, NimBLEConnInfo &connInfo) override {
    std::string value = characteristic->getValue();
    for (char c : value) {
      if (c == '\n' || c == '\r') {
        if (rxLine.length()) handleCommand(rxLine);
        rxLine = "";
      } else if (rxLine.length() < 48) {
        rxLine += c;
      } else {
        rxLine = "";
      }
    }
  }
};
Adafruit_PWMServoDriver pca(0x40);

const int SERVO_MIN_PULSE = 110;
const int SERVO_MAX_PULSE = 510;

// App channels S1..S8 map to PCA9685 channels 0..7.
const uint8_t servoChannel[8] = {0, 1, 2, 3, 4, 5, 6, 7};

int hipCenter[4] = {90, 90, 90, 90};
int legCenter[4] = {90, 90, 90, 90};
int hipDir[4] = {1, -1, 1, -1};
int legDir[4] = {1, -1, 1, -1};

const int STRIDE = 25;
const int LIFT_ANGLE = 30;

enum Movement { STOPPED, FORWARD, REVERSE, TURN_LEFT, TURN_RIGHT,
                FORWARD_LEFT, FORWARD_RIGHT, REVERSE_LEFT, REVERSE_RIGHT };
Movement movement = STOPPED;

int gaitStep = 0;
int gaitPhase = 0;
unsigned long lastGait = 0;
int speedPercent = 50;
int phaseTime = 165;
bool emergencyLatched = false;
bool autoMode = false;
int servoAngles[8] = {90, 90, 90, 90, 90, 90, 90, 90};

void sendTelemetry() {
  if (!bleClientConnected) return;
  String line = "STATUS:M=";
  line += emergencyLatched ? "ESTOP" : (autoMode ? "AUTO" : "MANUAL");
  line += ",E=";
  line += emergencyLatched ? "1" : "0";
  line += ",R=";
  line += movement == STOPPED ? "0" : "1";
  line += ",V=";
  line += String(speedPercent);
  // The current build has no verified battery ADC/divider, so report NA.
  line += ",B=NA,U=NA";
  for (int channel = 0; channel < 8; channel++) {
    line += ",S";
    line += String(channel + 1);
    line += "=";
    line += String(servoAngles[channel]);
  }
  line += "\n";
  sendStatus(line);
}

void setServo(uint8_t appChannel, int angle) {
  if (appChannel < 1 || appChannel > 8) return;
  angle = constrain(angle, 0, 180);
  servoAngles[appChannel - 1] = angle;
  int pulse = map(angle, 0, 180, SERVO_MIN_PULSE, SERVO_MAX_PULSE);
  pca.setPWM(servoChannel[appChannel - 1], 0, pulse);
}

void setHip(int leg, int relative) {
  int angle = constrain(hipCenter[leg] + relative * hipDir[leg], 0, 180);
  setServo(leg * 2 + 1, angle);
}

void setLeg(int leg, int relative) {
  int angle = constrain(legCenter[leg] + relative * legDir[leg], 0, 180);
  setServo(leg * 2 + 2, angle);
}

void standPose() {
  for (int leg = 0; leg < 4; leg++) {
    setHip(leg, 0);
    setLeg(leg, 0);
  }
}

void sitPose() {
  // Conservative crouch. Adjust after testing your linkage.
  for (int leg = 0; leg < 4; leg++) {
    setHip(leg, 0);
    setLeg(leg, -20);
  }
}

void liftPairA() { setLeg(0, -LIFT_ANGLE); setLeg(3, -LIFT_ANGLE); }
void lowerPairA() { setLeg(0, 0); setLeg(3, 0); }
void liftPairB() { setLeg(1, -LIFT_ANGLE); setLeg(2, -LIFT_ANGLE); }
void lowerPairB() { setLeg(1, 0); setLeg(2, 0); }

void forwardPairA() {
  setHip(0, STRIDE); setHip(3, STRIDE);
  setHip(1, -STRIDE); setHip(2, -STRIDE);
}
void forwardPairB() {
  setHip(1, STRIDE); setHip(2, STRIDE);
  setHip(0, -STRIDE); setHip(3, -STRIDE);
}
void reversePairA() {
  setHip(0, -STRIDE); setHip(3, -STRIDE);
  setHip(1, STRIDE); setHip(2, STRIDE);
}
void reversePairB() {
  setHip(1, -STRIDE); setHip(2, -STRIDE);
  setHip(0, STRIDE); setHip(3, STRIDE);
}
void leftPairA() {
  setHip(0, -STRIDE); setHip(3, STRIDE);
  setHip(1, STRIDE); setHip(2, -STRIDE);
}
void leftPairB() {
  setHip(1, -STRIDE); setHip(2, STRIDE);
  setHip(0, STRIDE); setHip(3, -STRIDE);
}
void rightPairA() {
  setHip(0, STRIDE); setHip(3, -STRIDE);
  setHip(1, -STRIDE); setHip(2, STRIDE);
}
void rightPairB() {
  setHip(1, -STRIDE); setHip(2, -STRIDE);
  setHip(0, -STRIDE); setHip(3, STRIDE);
}

void diagonalPairA(int forwardDirection, int lateralDirection) {
  const int forwardSign[4] = {1, -1, -1, 1};
  const int rightSign[4] = {1, -1, 1, -1};
  for (int leg = 0; leg < 4; leg++) {
    const int relative =
      (forwardSign[leg] * forwardDirection + rightSign[leg] * lateralDirection) * STRIDE / 2;
    setHip(leg, relative);
  }
}

void diagonalPairB(int forwardDirection, int lateralDirection) {
  const int forwardSign[4] = {-1, 1, 1, -1};
  const int rightSign[4] = {-1, 1, -1, 1};
  for (int leg = 0; leg < 4; leg++) {
    const int relative =
      (forwardSign[leg] * forwardDirection + rightSign[leg] * lateralDirection) * STRIDE / 2;
    setHip(leg, relative);
  }
}

void runGait() {
  if (gaitStep == 0) {
    if (gaitPhase == 0) liftPairA();
    else if (gaitPhase == 1) {
      if (movement == FORWARD) forwardPairA();
      else if (movement == REVERSE) reversePairA();
      else if (movement == TURN_LEFT) leftPairA();
      else if (movement == TURN_RIGHT) rightPairA();
      else if (movement == FORWARD_LEFT) diagonalPairA(1, -1);
      else if (movement == FORWARD_RIGHT) diagonalPairA(1, 1);
      else if (movement == REVERSE_LEFT) diagonalPairA(-1, -1);
      else if (movement == REVERSE_RIGHT) diagonalPairA(-1, 1);
    } else lowerPairA();

    if (++gaitPhase > 2) { gaitPhase = 0; gaitStep = 1; }
  } else {
    if (gaitPhase == 0) liftPairB();
    else if (gaitPhase == 1) {
      if (movement == FORWARD) forwardPairB();
      else if (movement == REVERSE) reversePairB();
      else if (movement == TURN_LEFT) leftPairB();
      else if (movement == TURN_RIGHT) rightPairB();
      else if (movement == FORWARD_LEFT) diagonalPairB(1, -1);
      else if (movement == FORWARD_RIGHT) diagonalPairB(1, 1);
      else if (movement == REVERSE_LEFT) diagonalPairB(-1, -1);
      else if (movement == REVERSE_RIGHT) diagonalPairB(-1, 1);
    } else lowerPairB();

    if (++gaitPhase > 2) { gaitPhase = 0; gaitStep = 0; }
  }
}

void startMovement(Movement next) {
  if (emergencyLatched) return;
  movement = next;
  gaitStep = 0;
  gaitPhase = 0;
  lastGait = millis();
}

void handleCommand(String cmd) {
  cmd.trim();
  if (!cmd.length()) return;

  if (cmd.startsWith("PING:")) {
    String reply = "PONG:";
    reply += cmd.substring(5);
    reply += "\n";
    sendStatus(reply);
    return;
  }

  if (cmd == "ESTOP") {
    emergencyLatched = true;
    movement = STOPPED;
    standPose();
    sendTelemetry();
    return;
  }

  if (cmd == "P:RESET") {
    emergencyLatched = false;
    autoMode = false;
    movement = STOPPED;
    standPose();
    sendTelemetry();
    return;
  }

  if (emergencyLatched) return;

  if (cmd == "FL") startMovement(FORWARD_LEFT);
  else if (cmd == "FR") startMovement(FORWARD_RIGHT);
  else if (cmd == "BL") startMovement(REVERSE_LEFT);
  else if (cmd == "BR") startMovement(REVERSE_RIGHT);
  else if (cmd == "F") startMovement(FORWARD);
  else if (cmd == "B") startMovement(REVERSE);
  else if (cmd == "L") startMovement(TURN_LEFT);
  else if (cmd == "R") startMovement(TURN_RIGHT);
  else if (cmd == "X") { movement = STOPPED; standPose(); }
  else if (cmd == "P:STAND" || cmd == "P:HOME") {
    movement = STOPPED; standPose();
  }
  else if (cmd == "P:SIT") {
    movement = STOPPED; sitPose();
  }
  else if (cmd == "P:WALK") startMovement(FORWARD);
  else if (cmd.startsWith("SPEED:")) {
    speedPercent = constrain(cmd.substring(6).toInt(), 0, 100);
    // Controls actual gait cadence from a 260 ms phase to a 70 ms phase.
    phaseTime = map(speedPercent, 0, 100, 260, 70);
  }
  else if (cmd.startsWith("S") && cmd.indexOf(':') > 1) {
    int colon = cmd.indexOf(':');
    int channel = cmd.substring(1, colon).toInt();
    int angle = cmd.substring(colon + 1).toInt();
    if (channel >= 1 && channel <= 8) setServo(channel, angle);
  }
  else if (cmd == "MODE:MANUAL") {
    autoMode = false;
  }
  else if (cmd == "MODE:AUTO") {
    // Autonomous driving is not implemented. Keep the reported mode MANUAL.
    autoMode = false;
  }

  sendTelemetry();
}

void setup() {
  Serial.begin(115200);
  Wire.begin(21, 22);
  pca.begin();
  pca.setPWMFreq(50);
  delay(300);
  standPose();

  NimBLEDevice::init("SPY-SPIDER");
  NimBLEDevice::setMTU(185);
  NimBLEServer *server = NimBLEDevice::createServer();
  server->setCallbacks(new SpiderServerCallbacks());
  NimBLEService *service = server->createService(SPIDER_SERVICE_UUID);

  NimBLECharacteristic *rxCharacteristic = service->createCharacteristic(
    SPIDER_RX_UUID,
    NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR
  );
  rxCharacteristic->setCallbacks(new SpiderRxCallbacks());

  txCharacteristic = service->createCharacteristic(
    SPIDER_TX_UUID,
    NIMBLE_PROPERTY::NOTIFY
  );

  // NimBLE 2.x starts the registered GATT services with the server.
  server->start();
  spiderAdvertising = NimBLEDevice::getAdvertising();
  spiderAdvertising->addServiceUUID(SPIDER_SERVICE_UUID);
  spiderAdvertising->setScanResponse(true);
  spiderAdvertising->start();

  Serial.println("SPY-SPIDER NimBLE ready; connect using Spy Spider Vision");
}

void loop() {
  if (!bleClientConnected) {
    if (wasConnected) {
      // A lost controller link stops the gait before advertising again.
      movement = STOPPED;
      standPose();
      wasConnected = false;
      if (spiderAdvertising) spiderAdvertising->start();
    }
    return;
  }

  if (!wasConnected) {
    wasConnected = true;
    sendTelemetry();
  }

  if (millis() - lastTelemetryAt >= 500) {
    lastTelemetryAt = millis();
    sendTelemetry();
  }

  if (!emergencyLatched && movement != STOPPED &&
      millis() - lastGait >= (unsigned long)phaseTime) {
    lastGait = millis();
    runGait();
  }
}

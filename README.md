# Spy Spider Vision — Android controller + ESP32-CAM

This Flutter project supports the two-board Spy Spider setup on Android:

- **Main ESP32 DevKit (original ESP32):** BLE device named `SPY-SPIDER`; controls the PCA9685 and eight servos.
- **AI Thinker ESP32-CAM:** creates the `SPIDER-CAM` Wi-Fi access point and serves an MJPEG stream.
- **Flutter app:** sends movement and servo commands over BLE and receives camera video over Wi-Fi. Both connections can be active at once.

This checkout does not contain an iOS Runner target. iPhone builds are not supported by this checkout yet.

## 1. Build the Android app

Install Flutter with Dart 3.13 or newer, Android SDK tools, and JDK 17 or newer. From the repository root, run `flutter doctor` and `flutter pub get`.

The repository intentionally omits the binary `android/gradle/wrapper/gradle-wrapper.jar`. Restore it once before the first local build.

**Windows PowerShell:**

```powershell
$wrapperTemplate = Join-Path $env:TEMP ("spy-spider-wrapper-" + [guid]::NewGuid().ToString())
flutter create --platforms=android $wrapperTemplate
Copy-Item (Join-Path $wrapperTemplate "android/gradle/wrapper/gradle-wrapper.jar") "android/gradle/wrapper/gradle-wrapper.jar"
```

**macOS or Linux:**

```sh
wrapper_tmp="$(mktemp -d)"
flutter create --platforms=android "$wrapper_tmp/wrapper_src"
cp "$wrapper_tmp/wrapper_src/android/gradle/wrapper/gradle-wrapper.jar" android/gradle/wrapper/gradle-wrapper.jar
chmod +x android/gradlew
rm -rf "$wrapper_tmp"
```

For local development, `flutter build apk --debug` creates a larger debug package intended for development and troubleshooting.

For a smaller install package, build release APKs split by phone architecture:

```sh
flutter pub get
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols
```

This creates one APK per architecture in `build/app/outputs/flutter-apk/` (for example, `app-arm64-v8a-release.apk`). Install the APK that matches the phone; most current Android phones use ARM64. Keep `build/symbols/` with the matching release because it is needed to decode obfuscated crash reports.

For Google Play, create an Android App Bundle with `flutter build appbundle --release --obfuscate --split-debug-info=build/symbols`; Google Play delivers the native libraries for each device architecture. The included Codemagic workflow builds the split release APKs and archives the symbol files. The repository currently signs release builds with the debug key, so configure a production signing key in Codemagic before Play Store distribution.

## 2. Upload the main ESP32 firmware

Open `firmware/main_esp32_spider/main_esp32_spider.ino` in Arduino IDE.

- Board: **DOIT ESP32 DEVKIT V1** or **ESP32 Dev Module** (original ESP32 radio supports Bluetooth 4.2).
- Install **NimBLE-Arduino 2.6.0**, **Adafruit PWM Servo Driver Library**, and its dependencies.
- PCA9685 address: `0x40`; SDA GPIO 21; SCL GPIO 22.
- App servo channels `S1`–`S8` map to PCA9685 outputs `0`–`7`.
- Bluetooth device name: `SPY-SPIDER`.

## 3. Upload the ESP32-CAM firmware

Open `firmware/esp32_cam_stream/esp32_cam_stream.ino` in Arduino IDE.

- Board: **AI Thinker ESP32-CAM**.
- Camera: OV2640 using the AI Thinker pin map.
- Wi-Fi SSID: `SPIDER-CAM`; password: `the password configured in the ESP32-CAM firmware`.
- Stream URL: `http://192.168.4.1:81/stream`.
- Test page: `http://192.168.4.1`.

In Camera Settings, use the stream URL above. The default is already set to this address.

## 4. Connect the phone

1. Open Spy Spider Vision, scan for BLE devices, select `SPY-SPIDER`, and connect. Grant the Bluetooth or legacy location permission when Android asks. Do not pair from the phone Bluetooth settings first.
2. Connect the phone's Wi-Fi to `SPIDER-CAM` using password `the password configured in the ESP32-CAM firmware`. If Android warns that the network has no internet, choose **Stay connected**.
3. Open the camera/control screen. If needed, set Camera Settings to `http://192.168.4.1:81/stream`.

The phone uses BLE for robot control and Wi-Fi for video simultaneously. The main ESP32 does not need to create a Wi-Fi network.

## 5. Command protocol

Commands are newline-terminated by the app BLE service and parsed by the main ESP32 firmware. The circular joystick selects among eight movement directions; diagonal sectors send the matching diagonal gait command.

| Command | Action |
|---|---|
| `F` / `B` | Forward / backward |
| `L` / `R` | Turn left / right |
| `FL` / `FR` | Forward-left / forward-right diagonal gait |
| `BL` / `BR` | Backward-left / backward-right diagonal gait |
| `X` | Stop movement and return to stand |
| `P:STAND` / `P:HOME` | Stand / home pose |
| `P:SIT` | Crouch pose |
| `P:WALK` | Walk forward |
| `P:RESET` | Clear the emergency-stop latch and stand |
| `ESTOP` | Emergency stop; movement remains locked until reset |
| `S1:90` … `S8:90` | Set one servo target angle (0–180 degrees) |
| `SPEED:50` | Set gait cadence (0–100); this is not a measured ground speed |
| `MODE:MANUAL` | Manual control |
| `MODE:AUTO` | Not implemented; firmware stays in manual mode |

The AI Detection screen runs object detection on the phone using Google ML Kit and actual ESP32-CAM frames. It does not currently send autonomous navigation or obstacle-avoidance commands. Battery and voltage readings are shown as unavailable until the robot has verified battery-sensing hardware.

## 6. Power and first test

- Never power the eight servos from the ESP32 3.3V pin or USB programmer.
- Use a separate regulated 5V servo supply with enough current for the servos.
- Connect servo-supply GND, PCA9685 GND, and main ESP32 GND together.
- Connect PCA9685 V+ to the servo supply positive and PCA9685 logic VCC to 3.3V.
- Power the ESP32-CAM from a stable 5V supply.
- Disconnect power before changing wiring.
- First test with the robot lifted off the floor. Verify each servo's center and direction before attempting to walk. Gait angles are starting values and may need mechanical calibration for your frame.

## Notes

- The main controller uses BLE GATT with Nordic-UART-compatible UUIDs. The previous Bluetooth Classic firmware will not work with this app.
- The app requests Android BLE permissions before scanning. It does not use the phone camera; video comes from the separate ESP32-CAM.
- Android cleartext HTTP is enabled for the local ESP32-CAM MJPEG stream.
- The Codemagic workflow restores `gradle-wrapper.jar` if it is missing. Local `local.properties` is generated by Flutter or Android Studio.

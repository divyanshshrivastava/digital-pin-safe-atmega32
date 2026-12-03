# DEVVAULT — Digital PIN Safe (ATmega32)

A non-volatile **4-digit Digital PIN Safe / Password-Based Door Lock** built on the **ATmega32** microcontroller in pure **AVR Assembly**. The system uses a 4×4 matrix keypad for PIN entry, a 16×2 alphanumeric LCD (4-bit mode) for status and menus, Green/Red LEDs and a buzzer for audio-visual feedback, and the ATmega32's internal EEPROM to persist the PIN, remaining login attempts, and access logs across power cycles.

---

## Key Features

- **EEPROM-Backed Persistence:** Stores the 4-digit PIN (initialized to a factory-default PIN on first boot), remaining attempts (`MAX_TRIES = 3`), and access counters in internal EEPROM (`MAGIC = 0xA6` at `0x08`), surviving power loss.
- **Startup Splash & Custom Icons:** Displays a `"DEVVAULT"` progress-bar animation and custom 5×8 CGRAM padlock icons (locked/unlocked) on the 16×2 LCD.
- **Masked PIN Entry with Peek & Toggle:** Briefly flashes each typed digit before masking it as `*`. Press `C` to toggle visibility between `*` and digits, or `B` to clear the entry.
- **Attempt Limit & Lockout Alarm:** Failed attempts display `ACCESS DENIED` / `ATTEMPTS LEFT: N` and activate the Red LED + buzzer (`PD6`) for ~1 s. Three wrong attempts trigger a 7-second `LOCKED OUT` countdown with a pulsing alarm (and resume lockout on reboot if power is cut mid-lockout).
- **Post-Unlock Menu & Auto-Lock:** Upon `ACCESS GRANTED`, the Green LED (`PD1`) illuminates for ~3 s and transitions to an interactive menu (`WELCOME USER!` -> `WHAT DO YOU WISH FOR?`):
  - `C` — View **Access Log** (`GRANTED: nn` / `DENIED : nn`; press `D` inside the log to reset counters)
  - `B` — Lock immediately
  - **Auto-Lock** — Automatically locks after ~10 s of inactivity (`AUTO LOCKED`)
- **In-System Password Change:** Pressing `D` 5 consecutive times on the main screen opens `CHANGE PASSWORD`, verifying the old PIN before writing the new 4-digit PIN to EEPROM.
- **Custom Hardware-Tested Keypad Mapping:** Built specifically around the non-standard/faulty physical 4×4 keypad layout (see [Custom Keypad Mapping](#custom-keypad-mapping)).

---

## Hardware Components & Pin Connections

### Components Used

| Component | Specification / Quantity | Purpose |
| --- | --- | --- |
| **Microcontroller** | ATmega32 (40-pin DIP) | 8-bit AVR MCU (32 KB Flash, 2 KB SRAM, 1 KB EEPROM) |
| **Display** | 16×2 Alphanumeric LCD | 4-bit mode UI, masked PIN entry, menus, and logs |
| **Keypad** | 4×4 Matrix Membrane Keypad | PIN entry and menu controls (custom firmware mapping) |
| **Clock Source** | 8 MHz Crystal + 2 × 22 pF capacitors | External oscillator across `XTAL1` / `XTAL2` |
| **Potentiometer** | 10 kΩ | LCD contrast adjustment (`VEE` / `V0`) |
| **Resistors** | 10 kΩ (`RESET` pull-up), 330 Ω (LEDs) | Reset stability and LED current limiting |
| **Indicators** | 1 × Green LED, 1 × Red LED, 1 × Buzzer | Access granted (`PD1`), denied/lockout alarm (`PD6`) |
| **Programmer** | USBasp with 10-pin ISP cable | Flash/EEPROM/fuse programming via `PORTB` |
| **Prototyping** | Breadboard & jumper wires | Circuit assembly |

### Pin Connections Summary ([`src/main.asm`](src/main.asm))

| Peripheral | ATmega32 Pins | Notes |
| --- | --- | --- |
| **4×4 Keypad** | `PA0–PA3` (rows, out), `PA4–PA7` (cols, in + pull-up) | Custom tested key mapping in `GET_KEY` |
| **16×2 LCD (4-bit)** | `PD2` (`RS`), `PD3` (`E`), `PC4–PC7` (`D4–D7`), `GND` (`RW`) | JTAG disabled (`JTD` in `MCUCSR`) to free `PC4–PC7` |
| **Green LED** | `PD1` (via 330 Ω resistor) | Active HIGH on `ACCESS GRANTED` / password change |
| **Red LED + Buzzer** | `PD6` (330 Ω resistor on LED) | Active HIGH on `ACCESS DENIED` / pulsing during `LOCKOUT` |
| **USBasp ISP** | `PB5` (`MOSI`), `PB6` (`MISO`), `PB7` (`SCK`), `RESET` | Kept free on `PORTB` for in-circuit programming |

See [`hardware/pin-connections.md`](hardware/pin-connections.md) for the complete 40-pin DIP table, LCD pinout, and internal EEPROM address map.

### Custom Keypad Mapping

> **Important:** The physical 4×4 keypad used in hardware had a non-standard/faulty key arrangement, so [`src/main.asm`](src/main.asm) (`GET_KEY`) implements a **custom, hardware-tested key mapping** instead of the conventional row–column layout. Do not replace it with a standard keypad mapping—refer to [`hardware/pin-connections.md`](hardware/pin-connections.md#key-mapping-in-srcmainasm) for the exact scanned row/column-to-key mapping used by the firmware.

---

## Working Principle & System Functionality

1. **Initialization (`RESET`):** Sets up the stack pointer, disables JTAG (`JTD`), configures `PORTA`/`PORTC`/`PORTD`, and runs `INIT_EEPROM`. If the setup marker (`0xA6` at `0x08`) is absent, the factory-default PIN on first boot, `3` attempts, and zeroed log counters are written to EEPROM.
2. **Boot & Lockout Recovery:** Plays the `"DEVVAULT"` splash bar, then checks `ATT_ADDR` (`0x05`). If `0` attempts remain, the system enters `LOCKOUT` immediately before accepting new input.
3. **PIN Entry & Verification (`MAIN`):** Prompts `DIGITAL LOCK` / `ENTER PASS:`. Typed characters are stored in SRAM (`BUF`), flashed briefly, and masked as `*`. Pressing `#` checks length (`4`) and compares against EEPROM addresses `0..3`.
4. **Access Outcomes & Menus:**
   - **Correct PIN (`GRANTED`):** Resets attempts to `3`, increments `OK_ADDR`, lights the Green LED (`PD1`), greets the user, and waits for `C` (Access Log), `B` (Lock), or 10 s inactivity (Auto-Lock).
   - **Wrong PIN (`DENIED`):** Decrements `tries` in EEPROM, increments `BAD_ADDR`, displays `ATTEMPTS LEFT: N`, and sounds the Red LED + buzzer (`PD6`). At `0` tries left, runs a 7-second `LOCKOUT` countdown before restoring `3` attempts.

---

## Technologies & Software Tools Used

- **Language:** AVR Assembly (`m32def.inc`)
- **IDE / Assembler:** Atmel Studio / Microchip Studio (`avrasm2`)
- **Simulation:** Proteus Design Suite
- **USBasp Driver:** Zadig (`libusb-win32`)
- **Flash & Fuse Programmer:** ProgISP, AVRDUDESS
- **Documentation:** [`docs/digital_safe_pin_atmega32.pdf`](docs/digital_safe_pin_atmega32.pdf)

---

## Hardware Demonstration

Real-world breadboard test captures (from [`docs/digital_safe_pin_atmega32.pdf`](docs/digital_safe_pin_atmega32.pdf)):

| Access Granted (Green LED ON) | Access Denied (Red LED ON) |
| :---: | :---: |
| ![Access Granted](images/access-granted.jpg) | ![Access Denied](images/access-denied.jpg) |

---

## Proteus Simulation

> [!WARNING]
> **Earlier Prototype Design — Not the Final Hardware Circuit:** [`Digital_Safe.pdsprj`](simulation/proteus-project/Digital_Safe.pdsprj) and [`proteus_sample_simulation.png`](simulation/proteus-project/proteus_sample_simulation.png) show an **early draft schematic** (`LM016L` LCD on `PORTA`, 4×3 keypad on `PORTB`, buzzer on `PD0`, LED on `PD1`). They do **not** match the final firmware in [`src/main.asm`](src/main.asm) or the breadboard photos above, which use the updated pinout in [`hardware/pin-connections.md`](hardware/pin-connections.md) (`PORTA` 4×4 keypad, `PORTC`/`PORTD` LCD, `PD1` Green LED, `PD6` Red LED + Buzzer) so `PORTB` remains free for USBasp ISP programming.

- **Proteus Project:** [`simulation/proteus-project/Digital_Safe.pdsprj`](simulation/proteus-project/Digital_Safe.pdsprj)
- **Simulation Schematic:** [`simulation/proteus-project/proteus_sample_simulation.png`](simulation/proteus-project/proteus_sample_simulation.png)

![Proteus Sample Simulation (Early Prototype)](simulation/proteus-project/proteus_sample_simulation.png)

---

## Repository Structure

```text
digital-pin-safe-atmega32/
├── README.md
├── .gitignore
├── src/
│   └── main.asm                                  # ATmega32 AVR assembly firmware
├── hardware/
│   └── pin-connections.md                        # Pinout, custom keypad mapping, & EEPROM map
├── images/
│   ├── access-granted.jpg                        # Hardware test — Access Granted
│   └── access-denied.jpg                         # Hardware test — Access Denied
├── simulation/
│   └── proteus-project/
│       ├── Digital_Safe.pdsprj                   # Proteus project file
│       └── proteus_sample_simulation.png         # Sample Proteus schematic screenshot
└── docs/
    └── digital_safe_pin_atmega32.pdf             # Project report
```

---

## Build & Programming Instructions (USBasp)

1. **Synchronize Clock Timing Constant (`F_CPU`) with Hardware Oscillator:**
   - `F_CPU` is a firmware timing constant used to compute delay and timeout loops; it does **not** configure the ATmega32's physical clock source (which is set via fuse bits).
   - [`src/main.asm`](src/main.asm) currently sets `.equ F_CPU = 1000000` (timing calculations assume **1 MHz**), whereas the documented hardware uses an **8 MHz** external crystal. Update `.equ F_CPU = 8000000` before assembling so firmware delays match the 8 MHz hardware clock.
2. **Assemble to `.hex`:**
   - Open [`src/main.asm`](src/main.asm) in Microchip Studio / Atmel Studio (device: **ATmega32**) or assemble with `avrasm2` to produce the `.hex` output.
3. **Install USBasp Driver:**
   - Plug in the USBasp programmer, launch **Zadig**, select **USBasp**, and install **`libusb-win32`**.
4. **Connect 10-Pin ISP Header:**
   - Wire `MOSI` (`PB5`), `MISO` (`PB6`), `SCK` (`PB7`), `RESET` (Pin 9), `VCC` (+5 V), and `GND` to the ATmega32.
5. **Burn Firmware with ProgISP:**
   - Open **ProgISP**, select **ATmega32**, and load the `.hex` file under **Flash**.
   - Configure the external crystal fuse bits (and enable **`EESAVE`** if you want saved PINs and access logs preserved across flashes).
   - Click **Auto** to erase, program, and verify.

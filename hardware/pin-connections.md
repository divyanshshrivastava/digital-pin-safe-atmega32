# Pin Connections — Digital PIN Safe (DevVault)

This pinout reflects the firmware in [`src/main.asm`](../src/main.asm) for the **ATmega32** (40-pin DIP) digital PIN safe ("DEVVAULT"), combined with the hardware components from the project report.

> **Note:** Earlier project report tables listed `PORTA` for the LCD and `PORTB` for the keypad. The actual firmware in `src/main.asm` uses **`PORTA` for the keypad**, **`PORTC` + `PORTD` for the 16×2 LCD**, and **`PD1` / `PD6` for the LEDs and buzzer**, leaving `PORTB` (`MOSI`/`MISO`/`SCK`) free for USBasp ISP programming.

---

## 1. Summary Table (ATmega32 Pinout)

| Component / Signal | ATmega32 Port Pin | 40-Pin DIP Pin | Direction / Mode | Notes |
| --- | --- | --- | --- | --- |
| **Keypad Rows (R1 – R4)** | `PA0 – PA3` | Pins 40 – 37 | Output | Scanned active-LOW (`DDRA = 0x0F`) |
| **Keypad Columns (C1 – C4)** | `PA4 – PA7` | Pins 36 – 33 | Input (pull-up) | Internal pull-ups enabled (`PORTA = 0xF0`) |
| **LCD `RS`** | `PD2` | Pin 16 | Output | Register Select (`0` = cmd, `1` = data) |
| **LCD `E` (Enable)** | `PD3` | Pin 17 | Output | Latches data on falling edge |
| **LCD `D4 – D7`** | `PC4 – PC7` | Pins 26 – 29 | Output | 4-bit data bus (`DDRC = 0xF0`; JTAG disabled via `JTD`) |
| **LCD `RW`** | `GND` | — | — | Tied to ground (write-only mode) |
| **Green LED** | `PD1` | Pin 15 | Output | Active HIGH; connect via `330 Ω` resistor to `GND` |
| **Red LED + Buzzer** | `PD6` | Pin 20 | Output | Active HIGH; both driven together (`330 Ω` series resistor for Red LED) |
| **Crystal Oscillator** | `XTAL1`, `XTAL2` | Pins 13, 12 | Clock | External `8 MHz` crystal with `2 × 22 pF` caps to `GND` (see clock note below) |
| **Reset** | `RESET` | Pin 9 | Input | `10 kΩ` pull-up to `+5 V` / USBasp `RESET` |
| **ISP Programming** | `PB5` (`MOSI`), `PB6` (`MISO`), `PB7` (`SCK`) | Pins 6, 7, 8 | ISP | Dedicated to USBasp programmer |
| **Power Supply** | `VCC`, `AVCC` / `GND` | Pins 10, 30 / 11, 31 | Power | `+5 V` regulated supply and common `GND` |

---

## 2. 16×2 Alphanumeric LCD (4-Bit Mode)

The LCD operates in 4-bit mode (`D0–D3` left unconnected). `JTD` is set in `MCUCSR` at startup so `PC4–PC7` function as standard GPIO instead of JTAG.

| LCD Pin | Name | Connection | Description |
| --- | --- | --- | --- |
| 1 | `VSS` | `GND` | Ground |
| 2 | `VDD` | `+5 V` | Power supply |
| 3 | `VEE` (`V0`) | `10 kΩ` potentiometer wiper | Contrast adjustment (potentiometer ends to `+5 V` and `GND`) |
| 4 | `RS` | `PD2` (Pin 16) | Register Select |
| 5 | `RW` | `GND` | Read/Write grounded (write-only) |
| 6 | `E` | `PD3` (Pin 17) | Enable pulse |
| 7 – 10 | `D0 – D3` | Not connected | Unused in 4-bit mode |
| 11 | `D4` | `PC4` (Pin 26) | Data bit 4 |
| 12 | `D5` | `PC5` (Pin 27) | Data bit 5 |
| 13 | `D6` | `PC6` (Pin 28) | Data bit 6 |
| 14 | `D7` | `PC7` (Pin 29) | Data bit 7 |
| 15 | `A` | `+5 V` | Backlight anode (use series resistor if required by module) |
| 16 | `K` | `GND` | Backlight cathode |

---

## 3. 4×4 Matrix Keypad (`PORTA`)

`PA0–PA3` drive one row LOW at a time while `PA4–PA7` read the columns with internal pull-ups enabled.

### Port Mapping

| Keypad Line | ATmega32 Pin | 40-Pin DIP Pin | Role |
| --- | --- | --- | --- |
| Row 1 | `PA0` | Pin 40 | Output (active LOW) |
| Row 2 | `PA1` | Pin 39 | Output (active LOW) |
| Row 3 | `PA2` | Pin 38 | Output (active LOW) |
| Row 4 | `PA3` | Pin 37 | Output (active LOW) |
| Column 1 | `PA4` | Pin 36 | Input with internal pull-up |
| Column 2 | `PA5` | Pin 35 | Input with internal pull-up |
| Column 3 | `PA6` | Pin 34 | Input with internal pull-up |
| Column 4 | `PA7` | Pin 33 | Input with internal pull-up |

### Key Mapping in `src/main.asm`

`GET_KEY` scans the matrix with the following active row/column mapping and key assignments:

| Scanned Row (`LOW`) | Scanned Column (`LOW`) | Code Label | Key Character Returned | Function in Firmware |
| --- | --- | --- | --- | --- |
| Row 1 (`PA0`) | Col 4 (`PA7`) | `KEY_A` | `'1'` | PIN digit |
| Row 2 (`PA1`) | Col 1 (`PA4`) | `KEY_4` | `'D'` | Change password (press 5×) / Reset log |
| Row 2 (`PA1`) | Col 2 (`PA5`) | `KEY_5` | `'C'` | Toggle show/hide PIN / Open Access Log |
| Row 2 (`PA1`) | Col 3 (`PA6`) | `KEY_6` | `'B'` | Clear entry / Lock from welcome / Cancel |
| Row 3 (`PA2`) | Col 1 (`PA4`) | `KEY_7` | `'#'` | Enter / Submit PIN |
| Row 3 (`PA2`) | Col 2 (`PA5`) | `KEY_8` | `'9'` | PIN digit |
| Row 3 (`PA2`) | Col 3 (`PA6`) | `KEY_9` | `'6'` | PIN digit |
| Row 4 (`PA3`) | Col 1 (`PA4`) | `KEY_STAR` | `'0'` | PIN digit |
| Row 4 (`PA3`) | Col 2 (`PA5`) | `KEY_0` | `'8'` | PIN digit |
| Row 4 (`PA3`) | Col 3 (`PA6`) | `KEY_HASH` | `'5'` | PIN digit |
| Row 4 (`PA3`) | Col 4 (`PA7`) | `KEY_D` | `'D'` | Change password (press 5×) / Reset log |

---

## 4. Indicators, EEPROM & Clock Notes

### Status LEDs and Buzzer (`PORTD`)
- **Green LED (`PD1`, Pin 15):** Connected through a `330 Ω` current-limiting resistor to `GND`. Turns ON for ~3 seconds on **Access Granted** and ~1 second after **Password Changed**.
- **Red LED + Buzzer (`PD6`, Pin 20):** Both share `PD6` (Red LED through a `330 Ω` series resistor to `GND`; buzzer to `GND`). Turns ON for ~1 second on **Access Denied** / **Wrong Length**, and pulses (0.5 s ON / 0.5 s OFF) during the 7-second **Lockout** countdown.

### Internal EEPROM Layout (`src/main.asm`)
- **Addresses `0 – 3`:** Stored 4-digit PIN (default on first boot: `"8565"`).
- **Address `5` (`ATT_ADDR`):** Remaining attempts (`MAX_TRIES = 3`), persisted across power cycles.
- **Address `6` (`OK_ADDR`):** Access granted counter (0–99).
- **Address `7` (`BAD_ADDR`):** Access denied counter (0–99).
- **Address `8` (`MAGIC_ADDR`):** Initialization marker `0xA6`.
- Enable the **EESAVE** fuse when reprogramming via USBasp if you want the stored PIN and counters preserved.

### Clock Configuration
- Hardware setup uses an **8 MHz** external crystal across `XTAL1` (Pin 13) and `XTAL2` (Pin 12) with two **22 pF** ceramic capacitors to `GND`.
- `src/main.asm` currently defines `.equ F_CPU = 1000000` (1 MHz). Update `F_CPU` to `8000000` in `src/main.asm` when programming the ATmega32 fuse bits for the 8 MHz external crystal so delay and timeout timings remain accurate.

### USBasp ISP Connections (`PORTB`)
| ISP Signal | ATmega32 Pin | 40-Pin DIP Pin |
| --- | --- | --- |
| `MOSI` | `PB5` | Pin 6 |
| `MISO` | `PB6` | Pin 7 |
| `SCK` | `PB7` | Pin 8 |
| `RESET` | `RESET` | Pin 9 |
| `VCC` | `VCC` | Pin 10 |
| `GND` | `GND` | Pin 11 |

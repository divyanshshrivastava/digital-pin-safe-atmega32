.include "m32def.inc"

.def temp   = r16
.def idx    = r17       ; loop counter
.def show   = r18       ; 0 = hidden (****), 1 = visible
.def key    = r19
.def count  = r24       ; number of characters typed
.def flag   = r25       ; 0 = password OK, 1 = wrong
.def tries  = r14       ; login attempts left
.def secs   = r15       ; lockout seconds left
.def dcount = r13       ; how many D presses in a row

; ---- SETTINGS YOU CAN CHANGE ----
.equ PASS_LEN   = 4                       ; number of digits in password (max 5)
.equ MAX_TRIES  = 3                       ; login attempts allowed
.equ LOCK_SECS  = 7                       ; lockout time in seconds (1 to 9)
.equ AUTO_SECS  = 10                      ; auto-lock after this many idle seconds
.equ F_CPU      = 1000000                 ; your clock in Hz (8 MHz = 8000000)
.equ ONE_SEC    = (F_CPU + 38500) / 77000 ; DELAY_LONG is about 77000 cycles
.equ HALF_UNITS = ONE_SEC / 2             ; for the lockout alarm pulse
.equ REST_UNITS = ONE_SEC - HALF_UNITS
.equ PEEK_UNITS = ONE_SEC / 3             ; how long the newest digit stays visible
.equ AUTO_OUT   = AUTO_SECS * F_CPU / 446000
.equ PASS_COL   = 0xC0 + 11               ; line 2, right after "ENTER PASS:"

; ---- EEPROM MAP ----
; 0..4 = password, 5 = attempts left, 6 = granted count,
; 7 = denied count, 8 = setup marker
.equ ATT_ADDR   = 5
.equ OK_ADDR    = 6
.equ BAD_ADDR   = 7
.equ MAGIC_ADDR = 8
.equ MAGIC      = 0xA6                    ; marker: EEPROM is set up

; ---- RAM: holds what has been typed ----
.dseg
BUF: .byte 6

.cseg
.org 0x0000
    rjmp RESET

; =========================================
; RESET
; =========================================
RESET:
    ldi temp, HIGH(RAMEND)
    out SPH, temp
    ldi temp, LOW(RAMEND)
    out SPL, temp

    ; Disable JTAG
    ldi temp, (1<<JTD)
    out MCUCSR, temp
    ldi temp, (1<<JTD)
    out MCUCSR, temp

    ; KEYPAD: PA0-PA3 outputs, PA4-PA7 inputs
    ldi temp, 0x0F
    out DDRA, temp
    ldi temp, 0xF0
    out PORTA, temp

    ; LCD: RS = PD2, EN = PD3, data on PC4-PC7
    sbi DDRD, PD2
    sbi DDRD, PD3
    ldi temp, 0xF0
    out DDRC, temp

    ; GREEN LED (PD1) and RED LED + BUZZER (PD6), all off
    sbi DDRD, PD1
    sbi DDRD, PD6
    cbi PORTD, PD1
    cbi PORTD, PD6

    rcall INIT_EEPROM           ; first boot: store defaults

    rcall LCD_INIT
    rcall LOAD_ICONS            ; padlock symbols into LCD memory
    rcall SPLASH                ; startup animation

    clr count
    clr flag
    clr show
    clr dcount

    ; attempts left survive power cuts
    ldi temp, ATT_ADDR
    rcall EEPROM_READ
    cpi r22, MAX_TRIES + 1
    brlo TRIES_OK
    ldi r22, MAX_TRIES          ; blank or invalid value
TRIES_OK:
    mov tries, r22
    tst tries
    brne BOOT_MAIN
    rjmp LOCKOUT                ; power was cut during a lockout: lock again

BOOT_MAIN:
    rcall SHOW_MAIN

; =========================================
; MAIN LOOP
; =========================================
MAIN:
    rcall GET_KEY

    cpi key, 'D'
    brne NOT_D
    inc dcount                  ; count D presses in a row
    mov temp, dcount
    cpi temp, 5
    brne MAIN
    clr dcount
    rjmp CHANGE_PASS            ; D pressed 5 times
NOT_D:
    clr dcount                  ; any other key breaks the D streak

    cpi key, '#'
    breq DO_ENTER

    cpi key, 'B'
    breq DO_CLEAR

    cpi key, 'C'
    breq DO_TOGGLE

    ; ---- normal character ----
    cpi count, PASS_LEN + 1
    brsh MAIN                   ; too many characters, ignore

    ; save typed character in RAM: BUF[count] = key
    ldi XH, HIGH(BUF)
    ldi XL, LOW(BUF)
    add XL, count
    ldi r22, 0
    adc XH, r22
    st  X, key

    cpi count, PASS_LEN
    brsh SET_BAD                ; extra character can never be correct

    ; compare with EEPROM[count]
    mov temp, count
    rcall EEPROM_READ           ; r22 = stored digit
    cp  r22, key
    breq PRINT_IT

SET_BAD:
    ldi flag, 1

PRINT_IT:
    rcall ECHO                  ; newest digit flashes, then turns into *
    inc count
    rjmp MAIN

; ---- C pressed: show / hide password ----
DO_TOGGLE:
    ldi temp, 1
    eor show, temp
    rcall REDRAW
    rjmp MAIN

; ---- B pressed: clear ----
DO_CLEAR:
    rcall SHOW_MAIN
    clr count
    clr flag
    clr show
    rjmp MAIN

; ---- # pressed: check ----
DO_ENTER:
    cpi count, PASS_LEN
    brne DENIED
    cpi flag, 0
    brne DENIED

; =========================================
; ACCESS GRANTED
; 1. ACCESS GRANTED, green LED turns on and stays on
; 2. WELCOME DEV!
; 3. WHAT DO YOU WISH / FOR?
;    B = lock again, C = access log, idle = auto lock
; =========================================
GRANTED:
    ldi temp, MAX_TRIES
    mov tries, temp
    rcall SAVE_TRIES

    ldi temp, OK_ADDR
    rcall INC_COUNT

    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_GRANTED*2)
    ldi ZL, LOW(MSG_GRANTED*2)
    rcall PRINT_STR

    sbi PORTD, PD1              ; green LED ON
    rcall DELAY_3S
    cbi PORTD, PD1              ; green LED OFF

    rcall DELAY_SEC

    ; screen 1
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_WELCOME*2)
    ldi ZL, LOW(MSG_WELCOME*2)
    rcall PRINT_STR

    ldi key, ' '
    rcall LCD_DATA
    ldi key, 1
    rcall LCD_DATA

    rcall DELAY_SEC

    ; screen 2
    rcall DRAW_WISH

WELCOME_WAIT:
    rcall WAIT_KEY_TO
    brcs AUTO_LOCK

    rcall GET_KEY

    cpi key, 'B'
    breq WELCOME_LOCK

    cpi key, 'C'
    brne WELCOME_WAIT

    rcall LOG_SCREEN
    rcall DRAW_WISH
    rjmp WELCOME_WAIT

WELCOME_LOCK:
    rjmp RESTART
AUTO_LOCK:
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_AUTO*2)
    ldi ZL, LOW(MSG_AUTO*2)
    rcall PRINT_STR
    ldi key, ' '
    rcall LCD_DATA
    ldi key, 0                  ; custom char 0 = closed padlock
    rcall LCD_DATA
    rcall DELAY_SEC
    rjmp RESTART

DRAW_WISH:
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_WISH*2)
    ldi ZL, LOW(MSG_WISH*2)
    rcall PRINT_STR
    ldi temp, 0xC0              ; line 2
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_FOR*2)
    ldi ZL, LOW(MSG_FOR*2)
    rcall PRINT_STR
    ret

; =========================================
; ACCESS DENIED
; Line 1: ACCESS DENIED
; Line 2: ATTEMPTS LEFT: N
; Red LED + buzzer (both on PD6) for 1 second
; =========================================
DENIED:
    dec tries
    rcall SAVE_TRIES            ; remembered even if power is cut

    ldi temp, BAD_ADDR          ; count this failed attempt
    rcall INC_COUNT

    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_DENIED*2)
    ldi ZL, LOW(MSG_DENIED*2)
    rcall PRINT_STR

    ldi temp, 0xC0              ; line 2
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_LEFT*2)
    ldi ZL, LOW(MSG_LEFT*2)
    rcall PRINT_STR

    ldi key, '0'
    add key, tries              ; attempts left as a digit
    rcall LCD_DATA

    sbi PORTD, PD6              ; RED LED + BUZZER ON
    rcall DELAY_1S
    cbi PORTD, PD6

    tst tries
    breq LOCKOUT                ; no attempts left -> lock the keypad

    rcall DELAY_SEC
    rjmp RESTART

; =========================================
; LOCKOUT
; Line 1: LOCKED OUT
; Line 2: WAIT: N SEC   (counts down every second)
; Red LED blinks and buzzer pulses once per second
; =========================================
LOCKOUT:
    ldi temp, LOCK_SECS
    mov secs, temp

    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_LOCK*2)
    ldi ZL, LOW(MSG_LOCK*2)
    rcall PRINT_STR

    ldi temp, 0xC0              ; line 2
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_WAIT*2)
    ldi ZL, LOW(MSG_WAIT*2)
    rcall PRINT_STR

LOCK_LOOP:
    ldi temp, 0xC0 + 6          ; position right after "WAIT: "
    rcall LCD_CMD
    ldi key, '0'
    add key, secs
    rcall LCD_DATA              ; seconds left

    ldi ZH, HIGH(MSG_SEC*2)
    ldi ZL, LOW(MSG_SEC*2)
    rcall PRINT_STR             ; " SEC"

    sbi PORTD, PD6              ; alarm pulse ON (red LED + buzzer)
    rcall DELAY_HALF
    cbi PORTD, PD6              ; alarm pulse OFF
    rcall DELAY_REST

    dec secs
    brne LOCK_LOOP

    ldi temp, MAX_TRIES         ; lockout over: attempts restored
    mov tries, temp
    rcall SAVE_TRIES

RESTART:
    cbi PORTD, PD1              ; green LED off
    cbi PORTD, PD6              ; red LED / buzzer off
    rcall SHOW_MAIN
    clr count
    clr flag
    clr show
    clr dcount
    rjmp MAIN

; =========================================
; CHANGE PASSWORD  (entered by pressing D five times)
; 1. ask for the OLD password
;      wrong  -> counts as a failed attempt (ACCESS DENIED / lockout)
;      B      -> cancel
; 2. ask for the NEW password
;      B      -> cancel
;      wrong length -> message, nothing changed
; 3. write new password into EEPROM
; =========================================
CHANGE_PASS:
    clr show                    ; always type hidden here
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_CHG*2)
    ldi ZL, LOW(MSG_CHG*2)
    rcall PRINT_STR
    ldi temp, 0xC0
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_OLD*2)
    ldi ZL, LOW(MSG_OLD*2)
    rcall PRINT_STR

    rcall READ_PASS             ; ends on # or B
    cpi key, 'B'
    breq CHG_CANCEL

    rcall CHECK_PASS            ; flag = 0 if old password is right
    tst flag
    brne CHG_BAD

    ; ---- old password correct: ask for the new one ----
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_CHG*2)
    ldi ZL, LOW(MSG_CHG*2)
    rcall PRINT_STR
    ldi temp, 0xC0
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_NEW*2)
    ldi ZL, LOW(MSG_NEW*2)
    rcall PRINT_STR

    rcall READ_PASS
    cpi key, 'B'
    breq CHG_CANCEL

    cpi count, PASS_LEN
    breq CHG_SAVE

    ; wrong length
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_LEN*2)
    ldi ZL, LOW(MSG_LEN*2)
    rcall PRINT_STR
    sbi PORTD, PD6
    rcall DELAY_1S
    cbi PORTD, PD6
    rcall DELAY_SEC
    rjmp RESTART

CHG_BAD:
    rjmp DENIED                 ; wrong old password counts as an attempt

CHG_CANCEL:
    rjmp RESTART

CHG_SAVE:
    clr idx
SAVE_LOOP:
    ldi XH, HIGH(BUF)
    ldi XL, LOW(BUF)
    add XL, idx
    ldi r22, 0
    adc XH, r22
    ld  r22, X                  ; r22 = new digit
    mov temp, idx               ; EEPROM address
    rcall EEPROM_WRITE
    inc idx
    cpi idx, PASS_LEN
    brne SAVE_LOOP

    ldi temp, MAX_TRIES
    mov tries, temp
    rcall SAVE_TRIES

    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_DONE*2)
    ldi ZL, LOW(MSG_DONE*2)
    rcall PRINT_STR
    sbi PORTD, PD1              ; green LED ON
    rcall DELAY_1S
    cbi PORTD, PD1
    rcall DELAY_SEC
    rjmp RESTART

; =========================================
; READ_PASS
; Reads up to PASS_LEN digits into BUF, showing * for each
; (the newest digit flashes briefly first).
; C and D are ignored. Ends when # or B is pressed
; (that key is returned in key). count = digits typed.
; =========================================
READ_PASS:
    clr count
RP_LOOP:
    rcall GET_KEY
    cpi key, '#'
    breq RP_END
    cpi key, 'B'
    breq RP_END
    cpi key, 'C'
    breq RP_LOOP
    cpi key, 'D'
    breq RP_LOOP
    cpi count, PASS_LEN
    brsh RP_LOOP                ; already full, ignore

    ldi XH, HIGH(BUF)
    ldi XL, LOW(BUF)
    add XL, count
    ldi r22, 0
    adc XH, r22
    st  X, key                  ; BUF[count] = key

    rcall ECHO
    inc count
    rjmp RP_LOOP
RP_END:
    ret

; =========================================
; ECHO
; key = real character just typed.
; show = 0: the real character appears for a moment, then is
;           replaced by *
; show = 1: the real character stays
; =========================================
ECHO:
    tst show
    brne ECHO_REAL
    rcall LCD_DATA              ; show the real digit
    rcall DELAY_PEEK
    ldi temp, 0x10              ; move cursor back one place
    rcall LCD_CMD
    ldi key, '*'                ; overwrite with *
ECHO_REAL:
    rcall LCD_DATA
    ret

; =========================================
; CHECK_PASS
; Compares BUF with the password in EEPROM.
; flag = 0 if equal, 1 if different
; =========================================
CHECK_PASS:
    cpi count, PASS_LEN
    breq CP_START
    ldi flag, 1
    ret
CP_START:
    clr idx
CP_LOOP:
    mov temp, idx
    rcall EEPROM_READ           ; r22 = stored digit
    ldi XH, HIGH(BUF)
    ldi XL, LOW(BUF)
    add XL, idx
    ldi r23, 0
    adc XH, r23
    ld  r23, X                  ; r23 = typed digit
    cp  r22, r23
    brne CP_BAD
    inc idx
    cpi idx, PASS_LEN
    brne CP_LOOP
    ldi flag, 0
    ret
CP_BAD:
    ldi flag, 1
    ret

; =========================================
; EEPROM
; =========================================
; First boot: copy default password (flash DEFPASS) into EEPROM
; addresses 0..PASS_LEN-1, set attempts and counters, then write marker.
INIT_EEPROM:
    ldi temp, MAGIC_ADDR
    rcall EEPROM_READ
    cpi r22, MAGIC
    breq INIT_DONE              ; already set up, keep stored data

    ldi ZH, HIGH(DEFPASS*2)
    ldi ZL, LOW(DEFPASS*2)
    ldi temp, 0
INIT_LOOP:
    lpm r22, Z+
    rcall EEPROM_WRITE
    inc temp
    cpi temp, PASS_LEN
    brne INIT_LOOP

    ldi temp, ATT_ADDR
    ldi r22, MAX_TRIES
    rcall EEPROM_WRITE
    ldi temp, OK_ADDR
    clr r22
    rcall EEPROM_WRITE
    ldi temp, BAD_ADDR
    clr r22
    rcall EEPROM_WRITE

    ldi temp, MAGIC_ADDR
    ldi r22, MAGIC
    rcall EEPROM_WRITE
INIT_DONE:
    ret

; Input: temp = address. Output: r22 = byte
EEPROM_READ:
    sbic EECR, EEWE
    rjmp EEPROM_READ
    clr r22
    out EEARH, r22
    out EEARL, temp
    sbi EECR, EERE
    in  r22, EEDR
    ret

; Input: temp = address, r22 = data
EEPROM_WRITE:
    sbic EECR, EEWE
    rjmp EEPROM_WRITE
    ldi r23, 0
    out EEARH, r23
    out EEARL, temp
    out EEDR, r22
    sbi EECR, EEMWE
    sbi EECR, EEWE
    ret

; Stores "tries" in EEPROM (only writes if it changed)
SAVE_TRIES:
    ldi temp, ATT_ADDR
    rcall EEPROM_READ
    cp  r22, tries
    breq ST_END
    mov r22, tries
    rcall EEPROM_WRITE
ST_END:
    ret

; Adds 1 to the counter at EEPROM address temp (stops at 99)
INC_COUNT:
    rcall EEPROM_READ
    cpi r22, 0xFF               ; blank EEPROM counts as 0
    brne IC_1
    clr r22
IC_1:
    cpi r22, 99
    brsh IC_END
    inc r22
    rcall EEPROM_WRITE
IC_END:
    ret

; =========================================
; ACCESS LOG SCREEN (opened with C on the welcome screen)
; Line 1: GRANTED: nn
; Line 2: DENIED : nn
; D = reset both counters, any other key = back
; =========================================
LOG_SCREEN:
    rcall SHOW_LOG
LOG_WAIT:
    rcall GET_KEY
    cpi key, 'D'
    brne LOG_EXIT
    ldi temp, OK_ADDR
    clr r22
    rcall EEPROM_WRITE
    ldi temp, BAD_ADDR
    clr r22
    rcall EEPROM_WRITE
    rcall SHOW_LOG
    rjmp LOG_WAIT
LOG_EXIT:
    ret

SHOW_LOG:
    rcall CLEAR_LCD
    ldi ZH, HIGH(MSG_LOGOK*2)
    ldi ZL, LOW(MSG_LOGOK*2)
    rcall PRINT_STR
    ldi temp, OK_ADDR
    rcall EEPROM_READ
    rcall PRINT_NUM

    ldi temp, 0xC0
    rcall LCD_CMD
    ldi ZH, HIGH(MSG_LOGBAD*2)
    ldi ZL, LOW(MSG_LOGBAD*2)
    rcall PRINT_STR
    ldi temp, BAD_ADDR
    rcall EEPROM_READ
    rcall PRINT_NUM
    ret

; Prints r22 as two digits (blank EEPROM = 0, above 99 = 99)
PRINT_NUM:
    cpi r22, 0xFF
    brne PN_1
    clr r22
PN_1:
    cpi r22, 100
    brlo PN_2
    ldi r22, 99
PN_2:
    ldi idx, '0'                ; tens digit
PN_TENS:
    cpi r22, 10
    brlo PN_PRINT
    subi r22, 10
    inc idx
    rjmp PN_TENS
PN_PRINT:
    ldi temp, '0'
    add r22, temp               ; units digit
    mov key, idx
    rcall LCD_DATA
    mov key, r22
    rcall LCD_DATA
    ret

; =========================================
; REDRAW PASSWORD AREA (for C show/hide)
; =========================================
REDRAW:
    ldi temp, PASS_COL
    rcall LCD_CMD

    tst count
    breq REDRAW_END

    ldi XH, HIGH(BUF)
    ldi XL, LOW(BUF)
    mov idx, count
REDRAW_LOOP:
    ld  key, X+
    tst show
    brne REDRAW_PRINT
    ldi key, '*'
REDRAW_PRINT:
    rcall LCD_DATA
    dec idx
    brne REDRAW_LOOP
REDRAW_END:
    ret

; =========================================
; STARTUP SPLASH
; Line 1: [lock] DEVVAULT [lock]
; Line 2: progress bar filling left to right
; =========================================
SPLASH:
    rcall CLEAR_LCD
    ldi temp, 0x82              ; line 1, column 3
    rcall LCD_CMD
    ldi key, 0
    rcall LCD_DATA              ; closed padlock
    ldi key, ' '
    rcall LCD_DATA
    ldi ZH, HIGH(MSG_NAME*2)
    ldi ZL, LOW(MSG_NAME*2)
    rcall PRINT_STR
    ldi key, ' '
    rcall LCD_DATA
    ldi key, 0
    rcall LCD_DATA

    ldi temp, 0xC0              ; line 2
    rcall LCD_CMD
    ldi idx, 16
SPL_BAR:
    ldi key, 0xFF               ; solid block
    rcall LCD_DATA
    rcall DELAY_LONG
    dec idx
    brne SPL_BAR
    rcall DELAY_HALF
    ret

; Load the two padlock symbols into LCD character memory
LOAD_ICONS:
    ldi temp, 0x40              ; CGRAM address 0
    rcall LCD_CMD
    ldi ZH, HIGH(ICONS*2)
    ldi ZL, LOW(ICONS*2)
    ldi idx, 16
LI_LOOP:
    lpm key, Z+
    rcall LCD_DATA
    dec idx
    brne LI_LOOP
    ret

; =========================================
; SHOW MAIN SCREEN
; =========================================
SHOW_MAIN:
    rcall CLEAR_LCD

    ldi ZH, HIGH(MSG_TITLE*2)
    ldi ZL, LOW(MSG_TITLE*2)
    rcall PRINT_STR
    ldi key, ' '
    rcall LCD_DATA
    ldi key, 0                  ; closed padlock
    rcall LCD_DATA

    ldi temp, 0xC0              ; start of line 2
    rcall LCD_CMD

    ldi ZH, HIGH(MSG_ENTER*2)
    ldi ZL, LOW(MSG_ENTER*2)
    rcall PRINT_STR
    ret

CLEAR_LCD:
    ldi temp, 0x01
    rcall LCD_CMD
    rcall DELAY_LONG
    ret

; Print null-terminated string from flash, Z = address*2
PRINT_STR:
    lpm r22, Z+
    tst r22
    breq PRINT_STR_END
    mov key, r22
    rcall LCD_DATA
    rjmp PRINT_STR
PRINT_STR_END:
    ret

; =========================================
; WAIT_KEY_TO
; Waits until any key is pressed or AUTO_SECS pass.
; Returns carry CLEAR if a key is pressed, carry SET on timeout.
; =========================================
WAIT_KEY_TO:
    ldi temp, 0xF0              ; all rows low
    out PORTA, temp
    ldi r23, AUTO_OUT
WK_OUT:
    ldi r20, 250
WK_MID:
    ldi r21, 255
WK_IN:
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0xF0
    brne WK_GOT                 ; a column went low = key pressed
    dec r21
    brne WK_IN
    dec r20
    brne WK_MID
    dec r23
    brne WK_OUT
    sec                         ; timed out
    ret
WK_GOT:
    clc
    ret

; =========================================
; KEYPAD (your scan and mapping)
; =========================================
GET_KEY:
SCAN:
    ; Row 1
    ldi temp, 0b11111110
    out PORTA, temp
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0b01110000
    breq KEY_A

    ; Row 2
    ldi temp, 0b11111101
    out PORTA, temp
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0b11100000
    breq KEY_4
    cpi temp, 0b11010000
    breq KEY_5
    cpi temp, 0b10110000
    breq KEY_6

    ; Row 3
    ldi temp, 0b11111011
    out PORTA, temp
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0b11100000
    breq KEY_7
    cpi temp, 0b11010000
    breq KEY_8
    cpi temp, 0b10110000
    breq KEY_9

    ; Row 4
    ldi temp, 0b11110111
    out PORTA, temp
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0b11100000
    breq KEY_STAR
    cpi temp, 0b11010000
    breq KEY_0
    cpi temp, 0b10110000
    breq KEY_HASH
    cpi temp, 0b01110000
    breq KEY_D

    rjmp SCAN

KEY_A:     ldi key, '1'
           rjmp KEY_DONE
KEY_5:     ldi key, 'C'
           rjmp KEY_DONE
KEY_6:     ldi key, 'B'
           rjmp KEY_DONE
KEY_7:     ldi key, '#'
           rjmp KEY_DONE
KEY_8:     ldi key, '9'
           rjmp KEY_DONE
KEY_9:     ldi key, '6'
           rjmp KEY_DONE
KEY_STAR:  ldi key, '0'
           rjmp KEY_DONE
KEY_0:     ldi key, '8'
           rjmp KEY_DONE
KEY_HASH:  ldi key, '5'
           rjmp KEY_DONE
KEY_4:     ldi key, 'D'
           rjmp KEY_DONE
KEY_D:     ldi key, 'D'

; Debounce + wait for release
KEY_DONE:
    rcall DEBOUNCE

WAIT_RELEASE:
    ldi temp, 0xF0
    out PORTA, temp
    nop
    nop
    in temp, PINA
    andi temp, 0xF0
    cpi temp, 0xF0
    brne WAIT_RELEASE

    rcall DEBOUNCE
    ret

; =========================================
; LCD (4-bit)
; =========================================
LCD_INIT:
    rcall DELAY_LONG

    ldi temp, 0x03
    rcall LCD_NIBBLE
    rcall DELAY_LONG

    ldi temp, 0x03
    rcall LCD_NIBBLE
    rcall DELAY

    ldi temp, 0x03
    rcall LCD_NIBBLE
    rcall DELAY

    ldi temp, 0x02
    rcall LCD_NIBBLE
    rcall DELAY

    ldi temp, 0x28
    rcall LCD_CMD
    ldi temp, 0x0C
    rcall LCD_CMD
    ldi temp, 0x01
    rcall LCD_CMD
    rcall DELAY_LONG
    ldi temp, 0x06
    rcall LCD_CMD
    ret

LCD_CMD:
    cbi PORTD, PD2
    mov key, temp
    swap temp
    andi temp, 0x0F
    rcall LCD_NIBBLE
    mov temp, key
    andi temp, 0x0F
    rcall LCD_NIBBLE
    ret

LCD_DATA:
    sbi PORTD, PD2
    mov temp, key
    swap temp
    andi temp, 0x0F
    rcall LCD_NIBBLE
    mov temp, key
    andi temp, 0x0F
    rcall LCD_NIBBLE
    ret

LCD_NIBBLE:
    andi temp, 0x0F
    lsl temp
    lsl temp
    lsl temp
    lsl temp
    out PORTC, temp

    sbi PORTD, PD3
    nop
    nop
    nop
    cbi PORTD, PD3

    rcall DELAY
    ret

; =========================================
; DELAYS (clobber r20, r21, r23)
; =========================================
DELAY:
    ldi r20, 20
D1: ldi r21, 255
D2: dec r21
    brne D2
    dec r20
    brne D1
    ret

DELAY_LONG:
    ldi r20, 100
D3: ldi r21, 255
D4: dec r21
    brne D4
    dec r20
    brne D3
    ret

DEBOUNCE:
    rcall DELAY_LONG
    rcall DELAY_LONG
    rcall DELAY_LONG
    ret

; ~3 seconds
DELAY_3S:
    rcall DELAY_1S
    rcall DELAY_1S
    rcall DELAY_1S
    ret
; ~1 second (buzzer on time)
DELAY_1S:
    ldi r23, ONE_SEC
DH1:
    rcall DELAY_LONG
    dec r23
    brne DH1
    ret

; ~half a second (lockout alarm pulse, splash end)
DELAY_HALF:
    ldi r23, HALF_UNITS
DHF:
    rcall DELAY_LONG
    dec r23
    brne DHF
    ret

; the other half of a second (alarm pause)
DELAY_REST:
    ldi r23, REST_UNITS
DRS:
    rcall DELAY_LONG
    dec r23
    brne DRS
    ret

; how long the newest typed digit stays visible
DELAY_PEEK:
    ldi r23, PEEK_UNITS
DPK:
    rcall DELAY_LONG
    dec r23
    brne DPK
    ret

; How long a message stays on screen
DELAY_SEC:
    ldi r23, 30
DS1:
    rcall DELAY_LONG
    dec r23
    brne DS1
    ret

; =========================================
; DEFAULT PASSWORD, ICONS AND TEXT (edit these)
; Keep the byte count of each line EVEN, including the 0s.
; Add one extra 0 at the end if the text length is odd.
; =========================================
DEFPASS:
    .db "8565"                  ; default password, used on first boot only

; Padlock symbols (5x8 pixels each): closed, then open
ICONS:
    .db 14,17,17,31,27,27,31,0
    .db 14,17,16,31,27,27,31,0

MSG_NAME:
    .db "DEVVAULT", 0, 0

MSG_TITLE:
    .db "DIGITAL LOCK", 0, 0

MSG_ENTER:
    .db "ENTER PASS:", 0

MSG_GRANTED:
    .db "ACCESS GRANTED", 0, 0

MSG_WELCOME:
    .db "WELCOME USER!", 0, 0

MSG_WISH:
    .db "WHAT DO YOU WISH", 0, 0

MSG_FOR:
    .db "FOR?", 0, 0

MSG_AUTO:
    .db "AUTO LOCKED", 0

MSG_DENIED:
    .db "ACCESS DENIED", 0

MSG_LEFT:
    .db "ATTEMPTS LEFT: ", 0

MSG_LOCK:
    .db "LOCKED OUT", 0, 0

MSG_WAIT:
    .db "WAIT: ", 0, 0

MSG_SEC:
    .db " SEC", 0, 0

MSG_CHG:
    .db "CHANGE PASSWORD", 0

MSG_OLD:
    .db "OLD PASS:", 0

MSG_NEW:
    .db "NEW PASS:", 0

MSG_LEN:
    .db "WRONG LENGTH", 0, 0

MSG_DONE:
    .db "PASSWORD CHANGED", 0, 0

MSG_LOGOK:
    .db "GRANTED: ", 0

MSG_LOGBAD:
    .db "DENIED : ", 0
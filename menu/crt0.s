; crt0.s : startup of the SD loader menu on the Atari 7800 (16 KB at $C000, cc65)
        .setcpu "6502"
        .export __STARTUP__ : absolute = 1
        .export _read512
        .import _main, zerobss, copydata
        .importzp sp, ptr1

.segment "CODE"
reset:
        sei
        cld
        ldx #$FF
        txs
        lda #$07
        sta $01                 ; INPTCTRL: lock, MARIA on, BIOS off
        lda #$60
        sta $3C                 ; CTRL: display off
        lda #0                  ; clear the 4 KB of console RAM
        tax
clear:
        .repeat 16, n
        sta $1800 + n * $100, x
        .endrepeat
        inx
        bne clear
        lda #<$2800
        sta sp
        lda #>$2800
        sta sp+1
        jsr zerobss
        jsr copydata
        jsr _main
hang:
        jmp hang

; void __fastcall__ read512(u8 *p): 512 bytes from the SD card
_read512:
        sta ptr1
        stx ptr1+1
        ldy #0
        ldx #2
byte:
        lda #$FF
        sta $4000               ; send FF; at the fast clock the byte takes 1.5 us
        nop
        nop
        nop
        lda $4000
        sta (ptr1),y
        iny
        bne byte
        inc ptr1+1
        dex
        bne byte
        rts

nmi:
        rti

.segment "VECTORS"
        .word nmi, reset, nmi

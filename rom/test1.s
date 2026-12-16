; test1.s : 16 KB test cartridge for the simulation. Blue background, one 16x16 sprite
; in the sixth zone that moves one pixel right each frame. The display list lives in RAM.
BACKGRND = $20
P0C1     = $21
P0C2     = $22
P0C3     = $23
MSTAT    = $28
DPPH     = $2C
DPPL     = $30
OFFSET   = $38
CTRL     = $3C
INPTCTRL = $01
DL       = $1800          ; sprite display list in RAM
EMPTY    = $1810          ; empty display list
xpos     = $80            ; zero page
AUDC0    = $15
AUDF0    = $17
AUDV0    = $19
INPT4    = $0C
SWCHA    = $0280

.segment "CODE"
reset:
        sei
        cld
        ldx #$FF
        txs
        lda #$07
        sta INPTCTRL        ; lock: MARIA on, BIOS off
        lda #$7F
        sta CTRL            ; DMA off
        lda #$94
        sta BACKGRND
        lda #$0F
        sta P0C1
        lda #$36
        sta P0C2
        lda #$C8
        sta P0C3
        lda #0
        sta OFFSET
        ; sprite DL: low, palette/width, high, hpos, end
        lda #$00
        sta DL+0
        lda #$1C            ; palette 0, width 4 bytes
        sta DL+1
        lda #$E0
        sta DL+2
        lda #20
        sta DL+3
        sta xpos
        lda #0
        sta DL+4
        sta DL+5
        sta EMPTY+0
        sta EMPTY+1
        lda #>dll
        sta DPPH
        lda #<dll
        sta DPPL
        jsr waitvbl
        lda #$40
        sta CTRL            ; DMA on, 160A
main:
        jsr waitvbl
        inc xpos
        lda SWCHA           ; joystick right: one extra step
        bmi noright
        inc xpos
noright:
        lda xpos
        sta DL+3
        lda #0              ; fire button: a tone
        bit INPT4
        bmi nofire
        lda #4
        sta AUDC0
        lda #12
        sta AUDF0
        lda #8
nofire: sta AUDV0
waitend:
        bit MSTAT
        bmi waitend
        jmp main

waitvbl:
        bit MSTAT
        bpl waitvbl
        rts

nmi:    rti

; zones: offset 15 = 16 lines; 15 zones + one of 3 lines = 243 lines
dll:
        .repeat 5
        .byte $0F, >EMPTY, <EMPTY
        .endrepeat
        .byte $0F, >DL, <DL
        .repeat 9
        .byte $0F, >EMPTY, <EMPTY
        .endrepeat
        .byte $02, >EMPTY, <EMPTY

; graphics: page $E0+n holds line n of the zone, counted from the bottom (n = 15 is the top line)
.segment "GFX"
        .repeat 16, n
        .if n = 15
          .byte $FF,$FF,$FF,$FF
        .elseif n = 0
          .byte $55,$55,$55,$55
        .else
          .byte $40,$AA,$AA,$01
        .endif
        .res 252, 0
        .endrepeat

.segment "VECTORS"
; $FFF8: region and signed-area start, as the NTSC BIOS expects. The cartridge is not
; signed, so with the BIOS it shows the logo and then drops to 2600 mode.
        .byte $FF, $C7
        .word nmi, reset, nmi

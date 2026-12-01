; One game step. The runner initializes R1 (player Y), R2 (velocity),
; R3 (biased obstacle X), R5 (gravity), R6 (flap velocity), and R7 (scroll speed).
IN R4, 0
ADD R2, R2, R5
; Select flap velocity when the button mask is 0xFF, otherwise keep gravity.
XOR R8, R2, R6
AND R8, R8, R4
XOR R2, R2, R8
ADD R1, R1, R2
SUB R3, R3, R7
OUT R1
OUT R3

* hello.asm -- the smallest Tang09 program: print a line and its arguments
*
*   python3 tools/as09.py examples/hello.asm -o HELLO.BIN
*   copy HELLO.BIN to the SD card, then at the prompt:  HELLO world

                INCLUDE "../include/tang09.inc"

                ORG     $1000
start           STX     argp            ; X = the command line arguments
                LDX     #msg
                JSR     OS_PUTS
                LDX     argp
                LDA     ,X
                BEQ     @done
                LDX     #args
                JSR     OS_PUTS
                LDX     argp
                JSR     OS_PUTS
@done           LDA     #13
                JSR     OS_PUTC
                RTS                     ; back to the TangOS prompt
msg             FCN     "Hello from the Tang09!"
args            FCN     "  You said: "
argp            RMB     2
                END     start

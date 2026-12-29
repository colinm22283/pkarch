`ifndef CONFIG_SVH
`define CONFIG_SVH

`define DEBUG_MODE 0
`define SERIAL_ASCII_MODE 1

`ifndef SYNTH
    `define ROB_COMMIT_COUNTER
    `define COMMIT_REGS_ENABLE
    `define COMMIT_PC_ENABLE
`endif

parameter COMMIT_DEBUG_REGFILE         = 0;

// CONFIGURABLE
parameter DISPATCH_WIDTH               = 2;

parameter INST_QUEUE_SIZE              = 4;

parameter IQ_IN_SIZE                   = 4;
parameter IQ_OUT_SIZE                  = 4;
parameter IQ_ACC_SIZE                  = 4;

parameter ROB_SIZE                     = 16;
parameter ROB_COMMIT_WIDTH             = 2;

parameter ISSUE_QUEUE_SIZE             = 4;
parameter ISSUE_WPORT_MEMORY           = 1;
parameter ALU_COUNT                    = 2;
parameter INTMUL_COUNT                 = 1;
parameter JMP_COUNT                    = 1;
parameter LSU_COUNT                    = 1;

parameter PRF_SIZE                     = 64;
parameter PRF_MEM_RPORTS               = 4;

parameter MEMORY_PORTS                 = 2;

parameter LSQ_DISPATCH_WIDTH           = 1;
parameter LSQ_READ_QUEUE_SIZE          = 4;
parameter LSQ_WRITE_QUEUE_SIZE         = 4;
parameter LSQ_MEMORY_PORTS             = 2;

parameter LSQ_DISPATCH_PIPELINE_LENGTH = 3;
// CONFIGURABLE

parameter RENAME_WIDTH       = DISPATCH_WIDTH;
parameter COMMIT_WIDTH       = DISPATCH_WIDTH;

parameter ROB_DISPATCH_WIDTH = DISPATCH_WIDTH;

parameter PRF_RPORTS         = 2 * DISPATCH_WIDTH;
parameter PRF_WPORTS         = ROB_COMMIT_WIDTH;
parameter PRF_RELPORTS       = RENAME_WIDTH;

parameter IQ_OUT_WIDTH       = IQ_COMMIT_WIDTH * DISPATCH_WIDTH;
parameter IQ_COMMIT_WIDTH    = IQ_ACC_SIZE;

parameter FU_COUNT           = ALU_COUNT + INTMUL_COUNT + JMP_COUNT;

parameter COMMIT_COUNT       = FU_COUNT + 2;

parameter RENAME_CP_WPORTS   = RENAME_WIDTH;
parameter RENAME_CP_FPORTS   = 1;

`endif


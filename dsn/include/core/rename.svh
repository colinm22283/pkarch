`ifndef RENAME_SVH
`define RENAME_SVH

`include "isa.svh"
`include "core/prf.svh"

typedef struct packed {
    bit valid;

    reg_addr_t isa_addr;
} rename_dispatch_port_i_t;

typedef struct packed {
    prf_addr_t prf_addr;
    prf_addr_t prev_addr;
} rename_dispatch_port_o_t;

typedef struct packed {
    rename_dispatch_port_i_t rs1, rs2;
    rename_dispatch_port_i_t rd;
} rename_dispatch_i_t;

typedef struct packed {
    bit ready;

    rename_dispatch_port_o_t rs1, rs2;
    rename_dispatch_port_o_t rd;
} rename_dispatch_o_t;

typedef struct packed {
    bit valid;

    bit jmp;

    prf_addr_t prf_addr;
    reg_addr_t isa_addr;
    prf_addr_t prev_addr;
} rename_commit_i_t;

typedef struct packed {
    bit ready;
} rename_commit_o_t;

typedef prf_addr_t rename_rat_t [REG_COUNT - 1:0];
typedef prf_addr_t rename_freelist_t [PRF_SIZE - 1:0];

`endif


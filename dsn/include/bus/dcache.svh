`ifndef DCACHE_SVH
`define DCACHE_SVH

`include "bus/bus.svh"
`include "config.svh"

typedef struct packed {
    bit req;

    bus_addr_t addr;
} cache_i_t;

typedef struct packed {
    bit ack;

    bus_data_t data;
} cache_o_t;

`endif


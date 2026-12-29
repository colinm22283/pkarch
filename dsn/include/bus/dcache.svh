`ifndef DCACHE_SVH
`define DCACHE_SVH

`include "bus/bus.svh"
`include "config.svh"

typedef struct packed {
    bit req;

    bus_size_t size;
    bus_addr_t addr;
} dcache_read_i_t;

typedef struct packed {
    bit ack;

    bus_data_t data;
} dcache_read_o_t;

typedef struct packed {
    bit req;

    bus_size_t size;
    bus_addr_t addr;
    bus_data_t data;
} dcache_write_i_t;

typedef struct packed {
    bit ack;
} dcache_write_o_t;

`endif


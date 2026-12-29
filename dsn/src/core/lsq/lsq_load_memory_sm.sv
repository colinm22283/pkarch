`timescale 1ns/100ps

`include "config.svh"
`include "isa.svh"
`include "core/lsq.svh"
`include "core/prf.svh"
`include "core/rob.svh"
`include "core/commit.svh"
`include "bus/bus.svh"
`include "bus/dcache.svh"
`include "test/logger.svh"

module lsq_load_memory_sm_m(
    input  logic clk_i,
    input  logic nrst_i,

    input  logic flush_i,

    input  dcache_read_o_t dcache_read_i,
    output dcache_read_i_t dcache_read_o,

    input  commit_o_t   commit_i,
    output commit_i_t   commit_o,

    input  logic valid_i,
    output logic ready_o,
    input  bus_size_t size_i,
    input  word_t     addr_i,
    input  reg_addr_t isa_addr_i,
    input  prf_addr_t rd_i,
    input  prf_addr_t prev_rd_i,
    input  rob_id_t   rob_id_i
);

    always_comb begin
        dcache_read_o.req  = valid_i;
        dcache_read_o.size = size_i;
        dcache_read_o.addr = addr_i;

        ready_o = dcache_read_i.ack && commit_i.ready;

        commit_o          = '0;
        commit_o.rob_id   = rob_id_i;
        commit_o.isa_addr = isa_addr_i;
        commit_o.rd_a     = 1'b1;
        commit_o.rd       = rd_i;
        commit_o.prev_rd  = prev_rd_i;
        commit_o.value    = dcache_read_i.data;
        commit_o.valid    = dcache_read_i.ack;
    end

endmodule



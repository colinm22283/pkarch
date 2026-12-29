`timescale 1ns/100ps

`include "config.svh"
`include "isa.svh"
`include "core/lsq.svh"
`include "core/prf.svh"
`include "core/rob.svh"
`include "core/commit.svh"
`include "bus/bus.svh"
`include "test/logger.svh"

module lsq_store_memory_sm_m(
    input  logic clk_i,
    input  logic nrst_i,

    input  dcache_write_o_t dcache_write_i,
    output dcache_write_i_t dcache_write_o,

    input  logic valid_i,
    output logic ready_o,
    output logic done_o,
    input  bus_size_t size_i,
    input  word_t     addr_i,
    input  word_t     value_i
);

    logic      valid_q, valid_d;
    bus_size_t size_q, size_d;
    word_t     addr_q, addr_d;
    word_t     value_q, value_d;

    always_ff @(posedge clk_i) begin
        if (!nrst_i) begin
            valid_q <= '0;
        end
        else begin
            valid_q <= valid_d;
            size_q  <= size_d;
            addr_q  <= addr_d;
            value_q <= value_d;
        end
    end

    always_comb begin
        valid_d = valid_q;
        size_d  = size_q;
        addr_d  = addr_q;
        value_d = value_q;

        ready_o = 1'b0;
        done_o  = '0;

        dcache_write_o.req  = valid_q;
        dcache_write_o.size = size_q;
        dcache_write_o.addr = addr_q;
        dcache_write_o.data = value_q;

        if (valid_q) begin
            if (dcache_write_i.ack) begin
                valid_d = '0;
                done_o  = 1'b1;
            end
        end

        if (!valid_d) begin
            ready_o = 1'b1;

            if (valid_i) begin
                valid_d = 1'b1;
                size_d  = size_i;
                addr_d  = addr_i;
                value_d = value_i;
            end
        end
    end

endmodule


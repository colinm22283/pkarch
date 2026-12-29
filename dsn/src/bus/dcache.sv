`include "bus/dcache.svh"

module dcache_m #(
    parameter integer SIZE = 256,
    parameter integer LINE_SIZE = 8,
    parameter integer ASSOCIATIVITY = 1
) (
    input  logic clk_i,
    input  logic nrst_i,

    input  cache_i_t cache_i,
    output cache_o_t cache_o,
);

endmodule


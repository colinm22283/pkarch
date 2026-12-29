`timescale 1ns/100ps

`include "isa.svh"
`include "core/fetch.svh"
`include "core/dispatch.svh"
`include "test/logger.svh"
`include "bus/icache.svh"

module fetch_m(
    input wire clk_i,
    input wire nrst_i,

    input  icache_o_t icache_i,
    output icache_i_t icache_o,

    input  fetch_jump_i_t jump_i,
    output fetch_jump_o_t jump_o,

    output logic flush_o,

    input  dispatch_o_t [DISPATCH_WIDTH - 1:0] dispatch_i,
    output dispatch_i_t [DISPATCH_WIDTH - 1:0] dispatch_o
);

    `DL_DEFINE(log, "fetch_m", `DL_CYAN, `DL_ENABLE_FETCH);

    logic nrst;
    reset_buf_m reset_buf(
        .clk_i(clk_i),
        .nrst_i(nrst_i),
        .nrst_o(nrst)
    );

    pc_t pc;
    pc_t predicted_pc;

    inst_t     [DISPATCH_WIDTH - 1:0] insts;
    dec_inst_t dec_insts [DISPATCH_WIDTH - 1:0];

    enum logic [1:0] {
        STATE_RUN,
        STATE_FLUSH
    } state;

    always_ff @(posedge clk_i) begin
        if (!nrst) begin
            state <= STATE_RUN;

            pc <= 0;
        end
        else begin
            case (state)
                STATE_RUN: begin
                    if (jump_i.valid) begin
                        state <= STATE_FLUSH;

                        pc <= jump_i.target;
                    end
                    else begin
                        if (dispatch_i[0].ready && icache_i.ack) begin
                            `DL(log, ("Instruction dispatch from %h, insts = %h", pc, insts));
                            pc <= predicted_pc;
                        end
                    end
                end

                STATE_FLUSH: begin
                    state <= STATE_RUN;
                end

                default: ;
            endcase
        end
    end

    always_comb begin
        logic got_branch;

        got_branch = 1'b0;

        icache_o.addr = pc;
        icache_o.req  = state == STATE_RUN;
        insts         = icache_i.data;
        predicted_pc  = pc + 8;

        dispatch_o    = '0;

        for (int i = 0; i < DISPATCH_WIDTH; i++) begin
            if (!got_branch) begin
                dispatch_o[i].pc = pc + i * 4;
                dispatch_o[i].dec_inst = dec_insts[i];
                dispatch_o[i].valid = icache_i.ack && state == STATE_RUN && !jump_i.valid;

                case (dec_insts[i].opcode)
                    OPCODE_BRANCH, OPCODE_LINK: begin
                        got_branch   = 1'b1;
                        predicted_pc = $signed(pc) + $signed(dec_insts[i].imm) + i * 4;
                    end

                    default: ;
                endcase
            end
        end

        jump_o.ready = state == STATE_RUN;
        flush_o      = state == STATE_FLUSH;
    end

    generate
        for (genvar i = 0; i < DISPATCH_WIDTH; i++) begin
            decoder_m decoder(
                .inst_i(insts[i]),
                .decoded_o(dec_insts[i])
            );
        end
    endgenerate

endmodule


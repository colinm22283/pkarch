`include "config.svh"
`include "core/rename.svh"
`include "core/prf.svh"
`include "test/logger.svh"

module rename_m(
`ifdef USE_POWER_PINS
    inout wire vccd1,
    inout wire vssd1,
`endif

    input wire clk_i,
    input wire nrst_i,

    input  wire flush_i,

    input  wire jump_i,
    output logic jump_accept_o,

    input  wire jump_commit_i,

    input  rename_dispatch_i_t [RENAME_WIDTH - 1:0] dispatch_i,
    output rename_dispatch_o_t [RENAME_WIDTH - 1:0] dispatch_o,

    input  rename_commit_i_t [COMMIT_WIDTH - 1:0] commit_i,
    output rename_commit_o_t [COMMIT_WIDTH - 1:0] commit_o,

    output prf_rel_i_t [PRF_RELPORTS - 1:0] prf_rel_o
);

    initial assert ((PRF_SIZE & (PRF_SIZE - 1)) == 0) else $fatal(1, "PRF_SIZE must be a power of 2");

    `DL_DEFINE(log, "rename_m", `DL_CYAN, `DL_ENABLE_RENAME);
    `DL_DEFINE(error, "rename_m ERROR", `DL_RED, 1);

    logic nrst;
    reset_buf_m reset_buf(
        .clk_i(clk_i),
        .nrst_i(nrst_i),
        .nrst_o(nrst)
    );

    typedef logic [$clog2(PRF_SIZE) - 1:0] fl_index_t;
    typedef logic [$clog2(PRF_SIZE + 1) - 1:0] fl_size_t;

    rename_rat_t spec_rat_q, spec_rat_d;
    rename_rat_t arch_rat_q, arch_rat_d;

    fl_index_t fl_head_q, fl_head_d;
    fl_index_t fl_tail_q, fl_tail_d;
    fl_size_t  fl_size_q, fl_size_d;
    fl_index_t fl_head_cp_q, fl_head_cp_d;
    rename_freelist_t freelist_q, freelist_d;

    always_ff @(posedge clk_i) begin
        if (!nrst) begin
            for (int i = 0; i < REG_COUNT; i++) begin
                spec_rat_q[i] <= PRF_ZERO_ADDR;
                arch_rat_q[i] <= PRF_ZERO_ADDR;
            end

            fl_head_q    <= '0;
            fl_tail_q    <= '0;
            fl_size_q    <= PRF_SIZE;
            fl_head_cp_q <= '0;
            for (int i = 0; i < PRF_SIZE; i++) begin
                freelist_q[i] <= $bits(prf_addr_t)'(i);
            end
        end
        else begin
            for (int i = 0; i < REG_COUNT; i++) begin
                spec_rat_q[i] <= spec_rat_d[i];
                arch_rat_q[i] <= arch_rat_d[i];
            end

            fl_head_q    <= fl_head_d;
            fl_tail_q    <= fl_tail_d;
            fl_size_q    <= fl_size_d;
            fl_head_cp_q <= fl_head_cp_d;
            for (int i = 0; i < PRF_SIZE; i++) begin
                freelist_q[i] <= freelist_d[i];
            end
        end
    end

    always_comb begin
        logic cont;

        for (int i = 0; i < REG_COUNT; i++) begin
            spec_rat_d[i] = spec_rat_q[i];
            arch_rat_d[i] = arch_rat_q[i];
        end

        fl_head_d    = fl_head_q;
        fl_tail_d    = fl_tail_q;
        fl_size_d    = fl_size_q;
        fl_head_cp_d = fl_head_cp_q;
        for (int i = 0; i < PRF_SIZE; i++) begin
            freelist_d[i] = freelist_q[i];
        end
        
        dispatch_o = '0;
        commit_o   = '0;
        prf_rel_o  = '0;

        if (flush_i) begin
            cont = 'b0;

            jump_accept_o = 'b0;
            commit_o = '0;

            spec_rat_d = arch_rat_q;
            fl_size_d = fl_size_q + (fl_head_q - fl_head_cp_q) % fl_size_t'(PRF_SIZE);
            fl_head_d = fl_head_cp_q;
        end
        else begin
            jump_accept_o = 'b1;

            cont = 'b1;
            for (int i = 0; i < RENAME_WIDTH; i++) begin
                prf_rel_o[i].rel  = '0;

                if (cont) begin
                    dispatch_o[i].ready = 1'b1;

                    for (int j = 0; j < 3; j++) begin
                        rename_dispatch_port_i_t porti;
                        rename_dispatch_port_o_t porto;

                        porto = '0;

                        case (j)
                            0: porti = dispatch_i[i].rs1;
                            1: porti = dispatch_i[i].rs2;
                            2: porti = dispatch_i[i].rd;
                        endcase

                        porto.prev_addr = spec_rat_d[porti.isa_addr];

                        if (j == 2) begin
                            if (porti.isa_addr == REG_ZERO) begin
                                porto.prf_addr = PRF_ZERO_ADDR;
                            end
                            else begin
                                dispatch_o[i].ready    = fl_size_d != '0;

                                porto.prf_addr = freelist_q[fl_head_d];

                                if (porti.valid && dispatch_o[i].ready) begin
                                    spec_rat_d[porti.isa_addr] = freelist_q[fl_head_d];
                                    fl_head_d = fl_index_t'((fl_head_d + fl_index_t'(1)) % fl_size_t'(PRF_SIZE));
                                    fl_size_d--;

                                    prf_rel_o[i].rel = 'b1;

                                    // cont = '0;
                                end
                            end
                        end
                        else begin
                            porto.prf_addr = spec_rat_d[porti.isa_addr];
                        end

                        if (!dispatch_o[i].ready) cont = '0;

                        case (j)
                            0: dispatch_o[i].rs1 = porto;
                            1: dispatch_o[i].rs2 = porto;
                            2: dispatch_o[i].rd  = porto;
                        endcase
                    end
                end

                prf_rel_o[i].addr = dispatch_o[i].rd.prf_addr;
            end
        end

        for (int i = 0; i < COMMIT_WIDTH; i++) begin
            commit_o[i].ready = 'b1;

            if (commit_i[i].valid && commit_i[i].isa_addr != REG_ZERO) begin
                if (commit_i[i].prev_addr != PRF_ZERO_ADDR) begin
                    freelist_d[fl_tail_d] = commit_i[i].prev_addr;

                    fl_tail_d = fl_index_t'((fl_tail_d + fl_index_t'(1)) % fl_size_t'(PRF_SIZE));
                    fl_size_d++;
                end

                fl_head_cp_d = fl_index_t'((fl_head_cp_d + fl_index_t'(1)) % fl_size_t'(PRF_SIZE));
                arch_rat_d[commit_i[i].isa_addr] = commit_i[i].prf_addr;
            end
        end
    end

endmodule


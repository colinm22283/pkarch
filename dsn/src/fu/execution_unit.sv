`include "config.svh"
`include "fu/issue_queue.svh"
`include "fu/execution_unit.svh"
`include "core/pc.svh"
`include "core/rob.svh"
`include "core/commit.svh"
`include "core/lsq.svh"
`include "fu/issue_queue.svh"
`include "isa.svh"

module execution_unit_m(
    input  logic clk_i,
    input  logic nrst_i,

    input  logic flush_i,

    input  rob_id_t rob_tail_id_i,

    input  iq_commit_o_t [IQ_OUT_WIDTH - 1:0] dispatch_i,
    output iq_commit_i_t [IQ_OUT_WIDTH - 1:0] dispatch_o,

    input  commit_o_t [FU_COUNT - 1:0] commit_i,
    output commit_i_t [FU_COUNT - 1:0] commit_o,

    input  lsq_commit_o_t lsq_commit_i,
    output lsq_commit_i_t lsq_commit_o
);

    fu_select_t disp_type [IQ_OUT_WIDTH - 1:0];

    generate
        for (genvar i = 0; i < IQ_OUT_WIDTH; i++) begin
            fu_sel_m fu_sel(
                .dec_inst_i(dispatch_i[i].data.dec_inst),
                .select_o(disp_type[i])
            );
        end
    endgenerate

    iq_commit_o_t alu_dispatchi [ALU_COUNT - 1:0];
    iq_commit_i_t alu_dispatcho [ALU_COUNT - 1:0];
    commit_o_t    alu_commiti   [ALU_COUNT - 1:0];
    commit_i_t    alu_commito   [ALU_COUNT - 1:0];

    iq_commit_o_t intmul_dispatchi [INTMUL_COUNT - 1:0];
    iq_commit_i_t intmul_dispatcho [INTMUL_COUNT - 1:0];
    commit_o_t    intmul_commiti   [INTMUL_COUNT - 1:0];
    commit_i_t    intmul_commito   [INTMUL_COUNT - 1:0];

    iq_commit_o_t jmp_dispatchi [JMP_COUNT - 1:0];
    iq_commit_i_t jmp_dispatcho [JMP_COUNT - 1:0];
    commit_o_t    jmp_commiti   [JMP_COUNT - 1:0];
    commit_i_t    jmp_commito   [JMP_COUNT - 1:0];

    iq_commit_o_t lsu_dispatchi;
    iq_commit_i_t lsu_dispatcho;

    logic                              lsu_sel_valid;
    logic [$clog2(IQ_OUT_WIDTH) - 1:0] lsu_sel;

    always_comb begin
        rob_id_t age, best_age;

        lsu_sel_valid = 1'b0;
        lsu_sel       = '0;
        age           = '0;
        best_age      = '0;

        for (int i = 0; i < IQ_OUT_WIDTH; i++) begin
            age = dispatch_i[i].data.rob_id - rob_tail_id_i;

            if (
                disp_type[i] == FU_LSU && dispatch_i[i].valid &&
                (!lsu_sel_valid || age < best_age)
            ) begin
                lsu_sel_valid = 1'b1;
                lsu_sel       = $bits(lsu_sel)'(i);
                best_age      = age;
            end
        end
    end

    generate
        for (genvar i = 0; i < ALU_COUNT; i++) begin : ALUS
            alu_m alu(
                .clk_i(clk_i),
                .nrst_i(nrst_i),

                .dispatch_i(alu_dispatchi[i]),
                .dispatch_o(alu_dispatcho[i]),

                .commit_i(alu_commiti[i]),
                .commit_o(alu_commito[i])
            );
        end

        for (genvar i = 0; i < INTMUL_COUNT; i++) begin : INTMULS
            intmul_m intmul(
                .clk_i(clk_i),
                .nrst_i(nrst_i),

                .flush_i(flush_i),

                .dispatch_i(intmul_dispatchi[i]),
                .dispatch_o(intmul_dispatcho[i]),

                .commit_i(intmul_commiti[i]),
                .commit_o(intmul_commito[i])
            );
        end

        for (genvar i = 0; i < JMP_COUNT; i++) begin : JMPS
            jmp_m jmp(
                .clk_i(clk_i),
                .nrst_i(nrst_i),

                .dispatch_i(jmp_dispatchi[i]),
                .dispatch_o(jmp_dispatcho[i]),

                .commit_i(jmp_commiti[i]),
                .commit_o(jmp_commito[i])
            );
        end
    endgenerate

    lsu_m lsu(
        .clk_i(clk_i),
        .nrst_i(nrst_i),

        .dispatch_i(lsu_dispatchi),
        .dispatch_o(lsu_dispatcho),

        .lsq_commit_i(lsq_commit_i),
        .lsq_commit_o(lsq_commit_o)
    );

    always_comb begin
        int alu_idx, intmul_idx, jmp_idx;
        alu_idx    = 0;
        intmul_idx = 0;
        jmp_idx    = 0;

        for (int i = 0; i < ALU_COUNT; i++) alu_dispatchi[i] = '0;
        for (int i = 0; i < INTMUL_COUNT; i++) intmul_dispatchi[i] = '0;
        for (int i = 0; i < JMP_COUNT; i++) jmp_dispatchi[i] = '0;
        lsu_dispatchi = '0;

        for (int i = 0; i < IQ_OUT_WIDTH; i++) begin
            case (disp_type[i])
                FU_ALU: begin
                    if (alu_idx != ALU_COUNT && dispatch_i[i].valid) begin
                        alu_dispatchi[alu_idx] = dispatch_i[i];

                        alu_idx++;
                    end
                end

                FU_INTMUL: begin
                    if (intmul_idx != INTMUL_COUNT && dispatch_i[i].valid) begin
                        intmul_dispatchi[intmul_idx] = dispatch_i[i];

                        intmul_idx++;
                    end
                end

                FU_JMP: begin
                    if (jmp_idx != JMP_COUNT && dispatch_i[i].valid) begin
                        jmp_dispatchi[jmp_idx] = dispatch_i[i];

                        jmp_idx++;
                    end
                end

                FU_LSU: begin
                    if (lsu_sel_valid && lsu_sel == $bits(lsu_sel)'(i)) begin
                        lsu_dispatchi = dispatch_i[i];
                    end
                end

                default: ;
            endcase
        end
    end

    always_comb begin
        int alu_idx, intmul_idx, jmp_idx;
        alu_idx    = 0;
        intmul_idx = 0;
        jmp_idx    = 0;

        for (int i = 0; i < IQ_OUT_WIDTH; i++) dispatch_o[i] = '0;

        for (int i = 0; i < IQ_OUT_WIDTH; i++) begin
            case (disp_type[i])
                FU_ALU: begin
                    if (alu_idx != ALU_COUNT && dispatch_i[i].valid) begin
                        dispatch_o[i]          = alu_dispatcho[alu_idx];

                        alu_idx++;
                    end
                end

                FU_INTMUL: begin
                    if (intmul_idx != INTMUL_COUNT && dispatch_i[i].valid) begin
                        dispatch_o[i]          = intmul_dispatcho[intmul_idx];

                        intmul_idx++;
                    end
                end

                FU_JMP: begin
                    if (jmp_idx != JMP_COUNT && dispatch_i[i].valid) begin
                        dispatch_o[i]          = jmp_dispatcho[jmp_idx];

                        jmp_idx++;
                    end
                end

                FU_LSU: begin
                    if (lsu_sel_valid && lsu_sel == $bits(lsu_sel)'(i)) begin
                        dispatch_o[i] = lsu_dispatcho;
                    end
                end

                default: ;
            endcase
        end
    end

    always_comb begin
        int i;
        i = 0;

        commit_o = '0;

        for (int j = 0; j < ALU_COUNT; j++) begin
            alu_commiti[j] = commit_i[i];
            commit_o[i]    = alu_commito[j];

            i++;
        end

        for (int j = 0; j < INTMUL_COUNT; j++) begin
            intmul_commiti[j] = commit_i[i];
            commit_o[i]    = intmul_commito[j];

            i++;
        end

        for (int j = 0; j < JMP_COUNT; j++) begin
            jmp_commiti[j] = commit_i[i];
            commit_o[i]    = jmp_commito[j];

            i++;
        end
    end

endmodule

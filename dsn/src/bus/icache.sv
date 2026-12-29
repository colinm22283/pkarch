`include "defs.svh"
`include "bus/bus.svh"
`include "bus/icache.svh"
`include "test/logger.svh"

module icache_m #(
    parameter integer INDEX_BITS = 10,
    parameter integer OFFSET_BITS = 5,
    parameter integer WAYS = 2,
    parameter integer TIMEOUT = 50
) (
    input wire clk_i,
    input wire nrst_i,

    input  icache_i_t icache_i,
    output icache_o_t icache_o,

    input  bus_miport_t mport_i,
    output bus_moport_t mport_o
);

    `DL_DEFINE(log, "icache_m", `DL_GREEN, `DL_ENABLE_ICACHE);

    localparam BLOCK_SIZE = (2 ** OFFSET_BITS) / 4;
    localparam SIZE = BLOCK_SIZE * (2 ** INDEX_BITS);
    localparam SET_COUNT = SIZE / BLOCK_SIZE;

    typedef logic [OFFSET_BITS - 1:0] offset_t;
    typedef logic [INDEX_BITS - 1:0] index_t;
    typedef logic [BUS_ADDR_WIDTH - INDEX_BITS - OFFSET_BITS - 1:0] tag_t;

    typedef logic [$clog2(WAYS) - 1:0] way_index_t;

    typedef union packed {
        bus_addr_t addr;
        struct packed {
            tag_t tag;
            index_t index;
            offset_t offset;
        } parts;
    } addr_t;

    typedef struct packed {
        bit valid;
        tag_t tag;
        word_t [BLOCK_SIZE - 1:0] mem;
    } way_t;

    typedef way_t set_t [WAYS - 1:0];

    set_t sets [SET_COUNT - 1:0];

    enum logic [0:0] {
        STATE_READY,
        STATE_FETCH
    } state;

    enum logic [1:0] {
        FSTATE_REQ,
        FSTATE_ACK,
        FSTATE_DONE
    } fstate;

    offset_t fetch_offset;
    index_t  fetch_index;
    bus_addr_t fetch_addr;

    addr_t test_addrs [DISPATCH_WIDTH - 1:0];
    logic [DISPATCH_WIDTH - 1:0] test_found;
    way_index_t test_way [DISPATCH_WIDTH - 1:0];

    addr_t bad_test;

    logic [$clog2(TIMEOUT + 1) - 1:0] timeout;

    always_ff @(posedge clk_i) begin
        if (!nrst_i) begin
            for (int i = 0; i < SET_COUNT; i++) begin
                for (int j = 0; j < WAYS; j++) begin
                    sets[i][j].valid <= 0;
                end
            end

            state <= STATE_READY;
        end
        else begin
            case (state)
                STATE_READY: begin
                    if (icache_i.req) begin
                        if (!(&test_found)) begin
                            state  <= STATE_FETCH;
                            fstate <= FSTATE_REQ;

                            timeout <= 0;

                            fetch_offset <= 0;
                            fetch_index  <= bad_test.parts.index;
                            fetch_addr   <= bad_test.addr & ~(BUS_ADDR_WIDTH'({OFFSET_BITS{1'b1}}));

                            for (int i = WAYS - 1; i > 0; i--) begin
                                sets[bad_test.parts.index][i] <= sets[bad_test.parts.index][i - 1];
                            end

                            sets[bad_test.parts.index][0].valid <= 0;
                            sets[bad_test.parts.index][0].tag <= bad_test.parts.tag;

                            `DL(log, ("Address 0x%h not found", bad_test.addr));
                        end
                    end
                end

                STATE_FETCH: begin
                    case (fstate)
                        FSTATE_REQ: begin
                            if (mport_i.ack) begin
                                fstate <= FSTATE_ACK;
                            end

                            if (timeout == ($clog2(TIMEOUT + 1))'(TIMEOUT)) begin
                                sets[fetch_index][0].valid <= 1;

                                state <= STATE_READY;
                            end
                            else timeout <= timeout + 1;
                        end

                        FSTATE_ACK: begin
                            if (!mport_i.ack) begin
                                if (fetch_offset == offset_t'(BLOCK_SIZE - 1)) begin
                                    sets[fetch_index][0].valid <= 1;

                                    state <= STATE_READY;
                                end
                                else fstate <= FSTATE_DONE;

                                sets[fetch_index][0].mem[fetch_offset] <= mport_i.data;

                                `DL(log, ("Load 0x%x into 0x%x from 0x%x, 0x%x", mport_i.data, fetch_index, mport_o.addr, fetch_offset));
                            end
                        end

                        FSTATE_DONE: begin
                            fstate <= FSTATE_REQ;

                            timeout <= 0;

                            fetch_addr <= fetch_addr + 4;
                            fetch_offset <= fetch_offset + 1;
                        end

                        default: ;
                    endcase
                end
            endcase
        end
    end

    always_comb begin
        case (state)
            STATE_READY: begin
                icache_o.ack  = &test_found;
                for (int i = 0; i < DISPATCH_WIDTH; i++) begin
                    icache_o.data[i] =
                        sets[
                            test_addrs[i].parts.index
                        ][test_way[i]].mem[
                            test_addrs[i].parts.offset / offset_t'(4)
                        ];
                end
            end

            default: begin
                icache_o.ack  = 0;
                icache_o.data = 0;
            end
        endcase

        mport_o      = '0;
        mport_o.rw   = BUS_RW_READ;
        mport_o.size = BUS_SIZE_WORD;
        mport_o.addr = fetch_addr;

        if (state == STATE_FETCH) begin
            case (fstate)
                FSTATE_REQ, FSTATE_ACK: begin
                    mport_o.req  = 1;
                end

                default: ;
            endcase
        end
    end

    always_comb begin
        bad_test = '0;

        for (int i = 0; i < DISPATCH_WIDTH; i++) begin
            test_addrs[i].addr = icache_i.addr + i * 4;
        end

        for (int j = 0; j < DISPATCH_WIDTH; j++) begin
            test_found[j] = 0;
            test_way[j] = 0;

            for (int i = 0; i < WAYS; i++) begin
                if (
                    sets[test_addrs[j].parts.index][i].valid &&
                    sets[test_addrs[j].parts.index][i].tag == test_addrs[j].parts.tag
                ) begin
                    test_found[j] = 1;
                    test_way[j] = $bits(way_index_t)'(i);
                end
            end

            if (!test_found[j]) begin
                bad_test = test_addrs[j];
            end
        end
    end

endmodule


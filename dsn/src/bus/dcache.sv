`timescale 1ns/100ps

// This is mosly LLM code

`include "bus/bus.svh"
`include "bus/dcache.svh"

// Write-back, write-allocate data cache with one read port and one write port.
//
// SIZE and LINE_SIZE are in bytes. Addresses at or above UNCACHED_BASE (MMIO)
// always go straight to the bus. UNCACHED_BASE must be line aligned, and a single
// access must not straddle it.
//
// On each port, the requester holds the request stable with req high until ack.
// The request completes on the clock edge where req and ack are both high, and
// read data is only valid in that cycle. Like the bus, byte and half reads are
// zero extended and unaligned accesses are allowed. An access that crosses a line
// boundary is done as two lookups, one per line.
//
// Both ports can hit in the same cycle, with ack in the same cycle as req. They
// share one miss handler. While it is busy, read hits still complete but writes
// wait.
//
// The ports are not ordered against each other. A read sees every write that was
// acked in an earlier cycle. If a read and a write to the same bytes are pending
// together, the requester must not rely on which one happens first.
//
// Memory is stale while a line is dirty, so other bus masters (the ICache
// included) don't see a store until its line is evicted.
module dcache_m #(
    parameter integer SIZE = 256,
    parameter integer LINE_SIZE = 8,
    parameter integer ASSOCIATIVITY = 1,
    parameter bus_addr_t UNCACHED_BASE = 32'h1000_0000
) (
    input  logic clk_i,
    input  logic nrst_i,

    input  dcache_read_i_t read_i,
    output dcache_read_o_t read_o,

    input  dcache_write_i_t write_i,
    output dcache_write_o_t write_o,

    input  bus_miport_t mport_i,
    output bus_moport_t mport_o
);

    localparam integer SET_COUNT  = SIZE / (LINE_SIZE * ASSOCIATIVITY);
    localparam integer LINE_WORDS = LINE_SIZE / 4;

    localparam integer OFFSET_BITS = $clog2(LINE_SIZE);
    localparam integer INDEX_BITS  = $clog2(SET_COUNT);
    localparam integer TAG_BITS    = BUS_ADDR_WIDTH - INDEX_BITS - OFFSET_BITS;

    // Keep these at least 1 bit wide when there is only one set, way or word
    localparam integer INDEX_WIDTH = SET_COUNT == 1 ? 1 : INDEX_BITS;
    localparam integer WAY_WIDTH   = ASSOCIATIVITY == 1 ? 1 : $clog2(ASSOCIATIVITY);
    localparam integer WORD_INDEX_WIDTH = LINE_WORDS == 1 ? 1 : $clog2(LINE_WORDS);

    generate
        if (LINE_SIZE < 4 || LINE_SIZE != 2 ** OFFSET_BITS) begin : gen_bad_line_size
            $error("dcache_m: LINE_SIZE must be a power of two of at least 4");
        end
        if (SET_COUNT < 1 || SET_COUNT != 2 ** INDEX_BITS || SIZE != SET_COUNT * LINE_SIZE * ASSOCIATIVITY) begin : gen_bad_size
            $error("dcache_m: SIZE / (LINE_SIZE * ASSOCIATIVITY) must be a power of two");
        end
    endgenerate

    typedef logic [OFFSET_BITS - 1:0]    offset_t;
    typedef logic [INDEX_WIDTH - 1:0]    index_t;
    typedef logic [TAG_BITS - 1:0]       tag_t;
    typedef logic [WAY_WIDTH - 1:0]      way_index_t;
    typedef logic [WORD_INDEX_WIDTH - 1:0]    word_index_t;
    typedef logic [LINE_SIZE * 8 - 1:0]  line_t;
    typedef logic [LINE_SIZE - 1:0]      line_mask_t;

    // An access aligned against a pair of lines. Element 0 is the line that
    // contains the address, and element 1 is the one after it.
    typedef line_t [1:0]      line_pair_t;
    typedef line_mask_t [1:0] mask_pair_t;

    function automatic index_t get_index(input bus_addr_t addr);
        return index_t'((addr >> OFFSET_BITS) & bus_addr_t'(SET_COUNT - 1));
    endfunction

    function automatic tag_t get_tag(input bus_addr_t addr);
        return tag_t'(addr >> (OFFSET_BITS + INDEX_BITS));
    endfunction

    function automatic bus_addr_t get_line_addr(input bus_addr_t addr, input logic second);
        return (addr & ~bus_addr_t'(LINE_SIZE - 1)) + (second ? bus_addr_t'(LINE_SIZE) : '0);
    endfunction

    function automatic logic [3:0] get_byte_mask(input bus_size_t size);
        case (size)
            BUS_SIZE_BYTE: return 4'b0001;
            BUS_SIZE_HALF: return 4'b0011;
            default:       return 4'b1111;
        endcase
    endfunction

    // Storage. The tag and line arrays don't need a reset.
    logic [ASSOCIATIVITY - 1:0] valid_q  [SET_COUNT - 1:0];
    logic [ASSOCIATIVITY - 1:0] dirty_q  [SET_COUNT - 1:0];
    way_index_t                 victim_q [SET_COUNT - 1:0];
    tag_t  [ASSOCIATIVITY - 1:0] tags    [SET_COUNT - 1:0];
    line_t [ASSOCIATIVITY - 1:0] lines   [SET_COUNT - 1:0];

    // Read port lookup
    logic       read_uncached;
    logic       read_crosses;
    bus_addr_t  read_line_addr;
    index_t     read_index;
    logic       read_hit;
    way_index_t read_way;
    bus_data_t  read_data;

    // Set while handling the second line of an access that crosses a boundary.
    // read_partial_q holds the bytes read from the first line.
    logic      read_second_q, read_second_d;
    bus_data_t read_partial_q, read_partial_d;

    always_comb begin
        logic [3:0] mask;
        mask_pair_t mask_pair;
        line_pair_t line_pair;

        read_uncached  = read_i.addr >= UNCACHED_BASE;
        read_line_addr = get_line_addr(read_i.addr, read_second_q);
        read_index     = get_index(read_line_addr);

        read_hit = 1'b0;
        read_way = '0;

        for (int i = 0; i < ASSOCIATIVITY; i++) begin
            if (valid_q[read_index][i] && tags[read_index][i] == get_tag(read_line_addr)) begin
                read_hit = 1'b1;
                read_way = way_index_t'(i);
            end
        end

        mask         = get_byte_mask(read_i.size);
        mask_pair    = mask_pair_t'(mask) << offset_t'(read_i.addr);
        read_crosses = |mask_pair[1];

        line_pair = '0;
        line_pair[read_second_q] = lines[read_index][read_way];

        line_pair = line_pair >> { offset_t'(read_i.addr), 3'b000 };
        read_data = line_pair[0][BUS_DATA_WIDTH - 1:0];

        for (int i = 0; i < 4; i++) begin
            if (!mask[i]) read_data[i * 8 +: 8] = '0;
        end

        if (read_second_q) read_data = read_data | read_partial_q;
    end

    // Write port lookup
    logic       write_uncached;
    logic       write_crosses;
    bus_addr_t  write_line_addr;
    index_t     write_index;
    logic       write_hit;
    way_index_t write_way;
    line_t      write_line;
    line_mask_t write_mask;

    logic write_second_q, write_second_d;

    always_comb begin
        mask_pair_t mask_pair;
        line_pair_t line_pair;

        write_uncached  = write_i.addr >= UNCACHED_BASE;
        write_line_addr = get_line_addr(write_i.addr, write_second_q);
        write_index     = get_index(write_line_addr);

        write_hit = 1'b0;
        write_way = '0;

        for (int i = 0; i < ASSOCIATIVITY; i++) begin
            if (valid_q[write_index][i] && tags[write_index][i] == get_tag(write_line_addr)) begin
                write_hit = 1'b1;
                write_way = way_index_t'(i);
            end
        end

        mask_pair     = mask_pair_t'(get_byte_mask(write_i.size)) << offset_t'(write_i.addr);
        line_pair     = line_pair_t'(write_i.data) << { offset_t'(write_i.addr), 3'b000 };
        write_crosses = |mask_pair[1];
        write_mask    = mask_pair[write_second_q];
        write_line    = line_pair[write_second_q];
    end

    // Miss handler. It also does the uncached accesses.
    enum logic [1:0] {
        STATE_IDLE,
        STATE_REQ,  // Bus request raised, waiting for ack to rise
        STATE_ACK,  // Waiting for ack to fall
        STATE_NEXT  // Drops req for a cycle between bus transactions
    } state_q, state_d;

    enum logic [1:0] {
        OP_BYPASS, // Uncached access
        OP_EVICT,  // Write back a dirty line
        OP_REFILL  // Read the missing line
    } op_q, op_d;

    logic        owner_q, owner_d; // Port being handled, 1 for the write port
    bus_addr_t   miss_addr_q, miss_addr_d;
    word_index_t word_q, word_d;
    way_index_t  way_q, way_d;

    logic read_pending, write_pending; // Ports that need the miss handler
    logic owner;

    always_comb begin
        read_pending  = read_i.req  && (read_uncached  || !read_hit);
        write_pending = write_i.req && (write_uncached || !write_hit);

        // If both ports are waiting, take turns
        if (state_q != STATE_IDLE)              owner = owner_q;
        else if (read_pending && write_pending) owner = !owner_q;
        else                                    owner = write_pending;
    end

    // Store hits only complete while the miss handler is idle, so a line can't
    // change while it is being written back
    logic write_accept;
    assign write_accept = write_i.req && !write_uncached && write_hit && state_q == STATE_IDLE;

    // Replacement: an invalid way if there is one, otherwise round robin
    bus_addr_t  miss_addr;
    index_t     miss_index;
    way_index_t victim;
    logic       set_full;
    logic       victim_dirty;

    always_comb begin
        if (state_q != STATE_IDLE) miss_addr = miss_addr_q;
        else                       miss_addr = owner ? write_line_addr : read_line_addr;

        miss_index = get_index(miss_addr);

        set_full = &valid_q[miss_index];
        victim   = victim_q[miss_index];

        for (int i = ASSOCIATIVITY - 1; i >= 0; i--) begin
            if (!valid_q[miss_index][i]) victim = way_index_t'(i);
        end

        // Include a store that is hitting the victim in this cycle
        victim_dirty = valid_q[miss_index][victim] && (
            dirty_q[miss_index][victim] ||
            (write_accept && write_index == miss_index && write_way == victim)
        );
    end

    logic      allocate, refill_we, refill_done, bypass_done;
    bus_addr_t word_offset;
    line_t     evict_line;

    always_comb begin
        state_d     = state_q;
        op_d        = op_q;
        owner_d     = owner_q;
        miss_addr_d = miss_addr_q;
        word_d      = word_q;
        way_d       = way_q;

        allocate    = 1'b0;
        refill_we   = 1'b0;
        refill_done = 1'b0;
        bypass_done = 1'b0;

        word_offset = bus_addr_t'({ word_q, 2'b00 });
        evict_line  = lines[miss_index][way_q] >> { word_q, 5'b00000 };

        mport_o     = '0;
        mport_o.req = state_q == STATE_REQ || state_q == STATE_ACK;

        case (op_q)
            OP_EVICT: begin
                mport_o.rw   = BUS_RW_WRITE;
                mport_o.size = BUS_SIZE_WORD;
                mport_o.addr = (bus_addr_t'(tags[miss_index][way_q]) << (OFFSET_BITS + INDEX_BITS))
                    | (bus_addr_t'(miss_index) << OFFSET_BITS)
                    | word_offset;
                mport_o.data = bus_data_t'(evict_line);
            end

            OP_REFILL: begin
                mport_o.rw   = BUS_RW_READ;
                mport_o.size = BUS_SIZE_WORD;
                mport_o.addr = miss_addr_q | word_offset;
            end

            default: begin
                mport_o.rw   = owner_q ? BUS_RW_WRITE : BUS_RW_READ;
                mport_o.size = owner_q ? write_i.size : read_i.size;
                mport_o.addr = owner_q ? write_i.addr : read_i.addr;
                mport_o.data = write_i.data;
            end
        endcase

        case (state_q)
            STATE_IDLE: begin
                if (read_pending || write_pending) begin
                    state_d     = STATE_REQ;
                    owner_d     = owner;
                    miss_addr_d = miss_addr;
                    word_d      = '0;
                    way_d       = victim;

                    if (owner ? write_uncached : read_uncached) begin
                        op_d = OP_BYPASS;
                    end
                    else if (victim_dirty) begin
                        op_d = OP_EVICT;
                    end
                    else begin
                        op_d     = OP_REFILL;
                        allocate = 1'b1;
                    end
                end
            end

            STATE_REQ: begin
                if (mport_i.ack) state_d = STATE_ACK;
            end

            STATE_ACK: begin
                if (!mport_i.ack) begin
                    state_d = STATE_NEXT;
                    word_d  = word_q + 1'b1;

                    case (op_q)
                        OP_EVICT: begin
                            if (word_q == word_index_t'(LINE_WORDS - 1)) begin
                                word_d   = '0;
                                op_d     = OP_REFILL;
                                allocate = 1'b1;
                            end
                        end

                        OP_REFILL: begin
                            refill_we = 1'b1;

                            if (word_q == word_index_t'(LINE_WORDS - 1)) begin
                                // The held request hits in the next cycle
                                refill_done = 1'b1;
                                state_d     = STATE_IDLE;
                            end
                        end

                        default: begin
                            bypass_done = 1'b1;
                            state_d     = STATE_IDLE;
                        end
                    endcase
                end
            end

            STATE_NEXT: state_d = STATE_REQ;
        endcase
    end

    // Port responses
    always_comb begin
        read_second_d  = read_second_q;
        read_partial_d = read_partial_q;

        read_o      = '0;
        read_o.data = read_uncached ? mport_i.data : read_data;

        if (read_uncached) begin
            read_o.ack = bypass_done && !owner_q;
        end
        else if (read_i.req && read_hit) begin
            read_second_d  = read_crosses && !read_second_q;
            read_partial_d = read_data;
            read_o.ack     = !read_second_d;
        end
    end

    always_comb begin
        write_second_d = write_second_q;

        write_o = '0;

        if (write_uncached) begin
            write_o.ack = bypass_done && owner_q;
        end
        else if (write_accept) begin
            write_second_d = write_crosses && !write_second_q;
            write_o.ack    = !write_second_d;
        end
    end

    // Line write port, shared by refills and store hits. They can't collide
    // because store hits need the miss handler to be idle.
    logic       line_we;
    index_t     line_index;
    way_index_t line_way;
    line_mask_t line_mask;
    line_t      line_data;

    always_comb begin
        if (refill_we) begin
            line_we    = 1'b1;
            line_index = miss_index;
            line_way   = way_q;
            line_mask  = line_mask_t'(4'b1111) << { word_q, 2'b00 };
            line_data  = {LINE_WORDS{mport_i.data}};
        end
        else begin
            line_we    = write_accept;
            line_index = write_index;
            line_way   = write_way;
            line_mask  = write_mask;
            line_data  = write_line;
        end
    end

    always_ff @(posedge clk_i) begin
        if (!nrst_i) begin
            state_q        <= STATE_IDLE;
            op_q           <= OP_BYPASS;
            owner_q        <= 1'b0;
            miss_addr_q    <= '0;
            word_q         <= '0;
            way_q          <= '0;
            read_second_q  <= 1'b0;
            read_partial_q <= '0;
            write_second_q <= 1'b0;

            for (int i = 0; i < SET_COUNT; i++) begin
                valid_q[i]  <= '0;
                dirty_q[i]  <= '0;
                victim_q[i] <= '0;
            end
        end
        else begin
            state_q        <= state_d;
            op_q           <= op_d;
            owner_q        <= owner_d;
            miss_addr_q    <= miss_addr_d;
            word_q         <= word_d;
            way_q          <= way_d;
            read_second_q  <= read_second_d;
            read_partial_q <= read_partial_d;
            write_second_q <= write_second_d;

            if (write_accept) dirty_q[write_index][write_way] <= 1'b1;

            if (allocate) begin
                valid_q[miss_index][victim] <= 1'b0;
                dirty_q[miss_index][victim] <= 1'b0;

                if (set_full) begin
                    victim_q[miss_index] <= victim == way_index_t'(ASSOCIATIVITY - 1) ? '0 : victim + 1'b1;
                end
            end

            if (refill_done) valid_q[miss_index][way_q] <= 1'b1;
        end
    end

    always_ff @(posedge clk_i) begin
        if (allocate) tags[miss_index][victim] <= get_tag(miss_addr);

        if (line_we) begin
            for (int i = 0; i < LINE_SIZE; i++) begin
                if (line_mask[i]) lines[line_index][line_way][i * 8 +: 8] <= line_data[i * 8 +: 8];
            end
        end
    end

endmodule

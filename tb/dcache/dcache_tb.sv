`timescale 1ns/100ps

`include "bus/bus.svh"
`include "bus/dcache.svh"

// Runs random traffic through one cache configuration and checks it against a
// byte array model
module dcache_test_m #(
    parameter integer SIZE = 256,
    parameter integer LINE_SIZE = 8,
    parameter integer ASSOCIATIVITY = 1
) (
    input  logic clk_i,
    input  logic nrst_i,
    output logic done_o,
    output int   errors_o
);

    localparam integer MEM_SIZE = 1024;
    localparam bus_addr_t MMIO = 32'h1000_0000;

    dcache_read_i_t  readi;
    dcache_read_o_t  reado;
    dcache_write_i_t writei;
    dcache_write_o_t writeo;

    bus_miport_t mporti;
    bus_moport_t mporto;

    bus_siport_t [1:0] sporti;
    bus_soport_t [1:0] sporto;

    dcache_m #(SIZE, LINE_SIZE, ASSOCIATIVITY) dcache(
        .clk_i(clk_i),
        .nrst_i(nrst_i),

        .read_i(readi),
        .read_o(reado),

        .write_i(writei),
        .write_o(writeo),

        .mport_i(mporti),
        .mport_o(mporto)
    );

    busarb_m #(1, 2, 1) arbiter(
        .clk_i(clk_i),
        .nrst_i(nrst_i),

        .mports_i(mporto),
        .mports_o(mporti),

        .sports_i(sporto),
        .sports_o(sporti)
    );

    ram_m #(0, MEM_SIZE) ram(
        .clk_i(clk_i),
        .nrst_i(nrst_i),

        .sport_i(sporti[0]),
        .sport_o(sporto[0])
    );

    // MMIO register that counts its accesses. ack is held for two cycles because
    // the arbiter uses the first one to select the slave.
    int mmio_count;
    logic mmio_busy, mmio_first;

    always_ff @(posedge clk_i) begin
        if (!nrst_i) begin
            mmio_count <= 0;
            mmio_busy  <= 0;
            mmio_first <= 0;
            sporto[1]  <= '0;
        end
        else begin
            sporto[1].ack <= mmio_first;
            mmio_first    <= 0;

            if (!sporti[1].req) mmio_busy <= 0;
            else if (!mmio_busy && sporti[1].addr == MMIO) begin
                mmio_busy      <= 1;
                mmio_first     <= 1;
                mmio_count     <= mmio_count + 1;
                sporto[1].ack  <= 1;
                sporto[1].data <= mmio_count + 1;
            end
        end
    end

    int bus_count;
    logic last_req;
    always_ff @(posedge clk_i) begin
        last_req <= mporto.req;
        if (!nrst_i) bus_count <= 0;
        else if (mporto.req && !last_req) bus_count <= bus_count + 1;
    end

    logic [7:0] model [MEM_SIZE - 1:0];

    task automatic READ(input bus_size_t size, input bus_addr_t addr, output bus_data_t data, output int cycles);
        @(negedge clk_i);
        readi = '{ req: 1, size: size, addr: addr };
        #1;

        cycles = 0;
        while (!reado.ack) begin
            @(negedge clk_i);
            #1;
            cycles++;
            if (cycles > 2000) $fatal(1, "%m: no ack for 0x%x", addr);
        end

        data = reado.data;
        @(posedge clk_i);
        #1;
        readi = '0;
    endtask

    task automatic WRITE(input bus_size_t size, input bus_addr_t addr, input bus_data_t data, output int cycles);
        @(negedge clk_i);
        writei = '{ req: 1, size: size, addr: addr, data: data };
        #1;

        cycles = 0;
        while (!writeo.ack) begin
            @(negedge clk_i);
            #1;
            cycles++;
            if (cycles > 2000) $fatal(1, "%m: no ack for 0x%x", addr);
        end

        @(posedge clk_i);
        #1;
        writei = '0;
    endtask

    task automatic CHECK(input string what, input bus_data_t actual, input bus_data_t expected);
        if (actual !== expected) begin
            errors_o++;
            $display("%m: %s: got 0x%x, expected 0x%x", what, actual, expected);
        end
    endtask

    // Bytes in use by each port during the random test. The ports aren't ordered
    // against each other, so they never use the same bytes at the same time, but
    // they do share lines and sets.
    int read_first, read_last, write_first, write_last;
    int hits, both_acked;

    always_ff @(posedge clk_i) begin
        if (!nrst_i) both_acked <= 0;
        else if (reado.ack && readi.req && writeo.ack && writei.req) both_acked <= both_acked + 1;
    end

    // Alternate between a small hot region and the whole memory
    function automatic int random_addr(input int n);
        return $urandom_range((n / 100) % 2 == 0 ? 60 : MEM_SIZE - 4);
    endfunction

    task automatic RANDOM_READS(input int count);
        for (int n = 0; n < count; n++) begin
            bus_size_t size;
            bus_data_t data, expected;
            int addr, bytes, cycles;

            size  = bus_size_t'($urandom_range(2));
            bytes = 1 << size;
            do addr = random_addr(n); while (addr <= write_last && addr + bytes - 1 >= write_first);

            read_first = addr;
            read_last  = addr + bytes - 1;

            expected = '0;
            for (int i = 0; i < bytes; i++) expected[i * 8 +: 8] = model[addr + i];

            READ(size, addr, data, cycles);
            CHECK($sformatf("read size %0d at 0x%x", bytes, addr), data, expected);
            if (cycles == 0) hits++;

            read_first = -1;
            read_last  = -1;

            repeat ($urandom_range(2)) @(posedge clk_i);
        end
    endtask

    task automatic RANDOM_WRITES(input int count);
        for (int n = 0; n < count; n++) begin
            bus_size_t size;
            bus_data_t data;
            int addr, bytes, cycles;

            size  = bus_size_t'($urandom_range(2));
            bytes = 1 << size;
            do addr = random_addr(n); while (addr <= read_last && addr + bytes - 1 >= read_first);

            write_first = addr;
            write_last  = addr + bytes - 1;

            data = $urandom;
            WRITE(size, addr, data, cycles);
            for (int i = 0; i < bytes; i++) model[addr + i] = data[i * 8 +: 8];

            write_first = -1;
            write_last  = -1;

            repeat ($urandom_range(2)) @(posedge clk_i);
        end
    endtask

    initial begin
        bus_data_t data, expected;
        int cycles, write_cycles, count;
        bus_addr_t addr;

        done_o      = 0;
        errors_o    = 0;
        hits        = 0;
        readi       = '0;
        writei      = '0;
        read_first  = -1;
        read_last   = -1;
        write_first = -1;
        write_last  = -1;

        for (int i = 0; i < MEM_SIZE; i++) begin
            model[i] = 8'($urandom);
            ram.mem[i / 4][(i % 4) * 8 +: 8] = model[i];
        end

        wait(!nrst_i);
        wait(nrst_i);

        // Refill, then hit without touching the bus
        READ(BUS_SIZE_WORD, 0, data, cycles);
        CHECK("miss refill count", bus_count, LINE_SIZE / 4);
        count = bus_count;
        READ(BUS_SIZE_WORD, 0, data, cycles);
        CHECK("hit latency", cycles, 0);

        // Both ports hit in the same cycle, and the read sees the old value
        expected = ram.mem[0];
        fork
            READ(BUS_SIZE_WORD, 0, data, cycles);
            WRITE(BUS_SIZE_WORD, 0, ~expected, write_cycles);
        join
        CHECK("simultaneous read latency", cycles, 0);
        CHECK("simultaneous write latency", write_cycles, 0);
        CHECK("simultaneous read data", data, expected);
        READ(BUS_SIZE_WORD, 0, data, cycles);
        CHECK("read after write", data, ~expected);
        CHECK("hit bus accesses", bus_count, count);
        CHECK("memory before eviction", ram.mem[0], expected);
        for (int i = 0; i < 4; i++) model[i] = ~expected[i * 8 +: 8];

        // Evicting the line writes it back
        for (int i = 1; i <= ASSOCIATIVITY; i++) begin
            READ(BUS_SIZE_WORD, i * SIZE / ASSOCIATIVITY, data, cycles);
        end
        CHECK("memory after eviction", ram.mem[0], ~expected);
        CHECK("eviction bus accesses", bus_count, count + (ASSOCIATIVITY + 1) * LINE_SIZE / 4);

        // Clean evictions don't write
        count = bus_count;
        READ(BUS_SIZE_WORD, 0, data, cycles);
        CHECK("clean eviction bus accesses", bus_count, count + LINE_SIZE / 4);

        // Reads hit while the write port is using the bus
        fork
            WRITE(BUS_SIZE_BYTE, MMIO, 0, write_cycles);
            begin
                repeat (2) @(posedge clk_i);
                READ(BUS_SIZE_WORD, 0, data, cycles);
                CHECK("hit under uncached write latency", cycles, 0);
                CHECK("hit under uncached write data", data, ~expected);
                CHECK("write still pending", 32'(writei.req), 1);
            end
        join

        // MMIO is never cached
        for (int i = 2; i <= 4; i++) begin
            READ(BUS_SIZE_WORD, MMIO, data, cycles);
            CHECK("mmio read", data, i);
        end
        CHECK("mmio accesses", mmio_count, 4);

        fork
            RANDOM_READS(12000);
            RANDOM_WRITES(12000);
        join

        // Read everything back, then the first half again to evict all dirty lines
        for (int i = 0; i < MEM_SIZE + MEM_SIZE / 2; i += 4) begin
            addr = i % MEM_SIZE;
            READ(BUS_SIZE_WORD, addr, data, cycles);
            CHECK("read back", data, { model[addr + 3], model[addr + 2], model[addr + 1], model[addr] });
        end

        for (int i = 0; i < MEM_SIZE; i++) begin
            CHECK($sformatf("memory at 0x%x", i), 32'(ram.mem[i / 4][(i % 4) * 8 +: 8]), 32'(model[i]));
        end

        $display("SIZE=%0d LINE_SIZE=%0d ASSOCIATIVITY=%0d: %0d load hits, %0d double acks, %0d errors",
            SIZE, LINE_SIZE, ASSOCIATIVITY, hits, both_acked, errors_o);
        done_o = 1;
    end

endmodule

module dcache_tb();

    wire clk, nrst;

    clk_rst_m clk_rst(
        .clk_o(clk),
        .nrst_o(nrst)
    );

    logic [4:0] done;
    int errors [4:0];

    dcache_test_m #(256, 8, 1)  direct (.clk_i(clk), .nrst_i(nrst), .done_o(done[0]), .errors_o(errors[0]));
    dcache_test_m #(256, 16, 2) two_way(.clk_i(clk), .nrst_i(nrst), .done_o(done[1]), .errors_o(errors[1]));
    dcache_test_m #(128, 32, 4) full   (.clk_i(clk), .nrst_i(nrst), .done_o(done[2]), .errors_o(errors[2]));
    dcache_test_m #(64, 4, 1)   word   (.clk_i(clk), .nrst_i(nrst), .done_o(done[3]), .errors_o(errors[3]));
    dcache_test_m #(192, 16, 3) three  (.clk_i(clk), .nrst_i(nrst), .done_o(done[4]), .errors_o(errors[4]));

    initial begin
        #1;
        clk_rst.RESET();

        wait(&done);

        if (errors.sum() == 0) $display("dcache_tb: PASS");
        else $fatal(1, "dcache_tb: FAIL");

        $finish;
    end

endmodule

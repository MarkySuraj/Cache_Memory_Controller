`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// Testbench for cache_controller.
// This is simulation-only code. The memory array below is NOT part of the cache
// hardware; it models a simple main memory for Icarus Verilog simulation.
// -----------------------------------------------------------------------------

module tb_cache_controller;

    reg clk;                 // Testbench-generated clock.
    reg reset;               // Active-high reset.
    reg req_valid;           // Testbench acts as the CPU request-valid signal.
    wire req_ready;          // Controller tells the testbench it can accept a request.
    reg [7:0] req_addr;      // Address supplied by the simulated CPU.
    reg req_write;           // 0 = read; 1 = write.
    reg [7:0] req_wdata;     // Data supplied for a write.

    wire resp_valid;         // Controller indicates that a response is available.
    wire [7:0] resp_rdata;   // Data returned by the controller.
    wire hit;                // Hit status pulse.
    wire miss;               // Miss status pulse.

    wire mem_req;            // Controller's memory request.
    wire mem_we;             // Memory operation type.
    wire [7:0] mem_addr;     // Address sent to memory.
    wire [7:0] mem_wdata;    // Data sent for a memory write.
    reg [7:0] mem_rdata;     // Data returned by memory.
    reg mem_ready;           // Memory completion indication.

    reg [7:0] main_memory [0:255]; // 256 bytes, addressed by an 8-bit address.
    integer i;                     // Loop variable for memory initialization.

    // Instantiate the cache controller and connect every interface signal.
    Cache_alll dut (
        .clk(clk),
        .reset(reset),
        .req_valid(req_valid),
        .req_ready(req_ready),
        .req_addr(req_addr),
        .req_write(req_write),
        .req_wdata(req_wdata),
        .resp_valid(resp_valid),
        .resp_rdata(resp_rdata),
        .hit(hit),
        .miss(miss),
        .mem_req(mem_req),
        .mem_we(mem_we),
        .mem_addr(mem_addr),
        .mem_wdata(mem_wdata),
        .mem_rdata(mem_rdata),
        .mem_ready(mem_ready)
    );

    // Generate a 10 ns clock period (toggle every 5 ns).
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // Initialize main memory with a known pattern for repeatable tests.
    initial begin
        for (i = 0; i < 256; i = i + 1)
            main_memory[i] = i ^ 8'h5A; // Example deterministic byte pattern.

        main_memory[8'h14] = 8'h25; // Address 0x14 contains 0x25.
        main_memory[8'h24] = 8'hA4; // Address 0x24 contains 0xA4.
        main_memory[8'h34] = 8'h5C; // Address 0x34 contains 0x5C.
    end

    // Simple memory model: accept a request and respond one clock later.
    // mem_ready is raised for one cycle; writes update main_memory.
    reg mem_pending;
    reg pending_we;
    reg [7:0] pending_addr;
    reg [7:0] pending_wdata;

    always @(posedge clk) begin
        mem_ready <= 1'b0; // Default: no completion unless a request is pending.

        if (reset) begin
            mem_pending <= 1'b0; // Cancel any simulated transaction during reset.
        end else begin
            if (mem_req && !mem_pending) begin
                mem_pending <= 1'b1;       // Remember the incoming memory operation.
                pending_we <= mem_we;      // Save read/write direction.
                pending_addr <= mem_addr;  // Save memory address.
                pending_wdata <= mem_wdata;// Save data for writes.
            end else if (mem_pending) begin
                if (pending_we) begin
                    main_memory[pending_addr] <= pending_wdata; // Complete write.
                end else begin
                    mem_rdata <= main_memory[pending_addr]; // Return read data.
                end
                mem_ready <= 1'b1;          // Tell controller the operation is complete.
                mem_pending <= 1'b0;        // Clear pending transaction.
            end
        end
    end

    // Task: issue one request and wait until the controller responds.
    task do_request;
        input [7:0] address;
        input       is_write;
        input [7:0] write_data;
        input [7:0] expected_data;
        input       expected_hit;
        integer timeout_count;
        reg observed_hit;
        reg observed_miss;
        begin
            observed_hit = 1'b0;  // Remember whether the lookup reported a hit.
            observed_miss = 1'b0; // Remember whether the lookup reported a miss.

            // Wait until the cache can accept a new request.
            @(negedge clk);
            while (!req_ready) @(negedge clk);

            req_addr  = address;
            req_write = is_write;
            req_wdata = write_data;
            req_valid = 1'b1;

            // Keep request valid through the next rising edge where it is accepted.
            @(negedge clk);
            req_valid = 1'b0;

            // Wait for response, with a timeout to avoid a hung simulation.
            timeout_count = 0;
            while (!resp_valid && timeout_count < 100) begin
                // Capture the one-cycle hit/miss pulse when it occurs.
                if (hit)  observed_hit = 1'b1;
                if (miss) observed_miss = 1'b1;
                @(negedge clk);
                timeout_count = timeout_count + 1;
            end

            // Also capture status in case it coincides with the response.
            if (hit)  observed_hit = 1'b1;
            if (miss) observed_miss = 1'b1;

            if (!resp_valid) begin
                $display("FAIL: Timeout for address 0x%02h", address);
                $finish;
            end

            // For a write, response data is not the main criterion; for reads,
            // compare the returned byte with the expected byte.
            if (!is_write && resp_rdata !== expected_data) begin
                $display("FAIL: Read 0x%02h returned 0x%02h, expected 0x%02h",
                         address, resp_rdata, expected_data);
                $finish;
            end

            if (observed_hit !== expected_hit) begin
                $display("FAIL: address 0x%02h hit status was %b, expected %b",
                         address, observed_hit, expected_hit);
                $finish;
            end

            if (observed_miss === expected_hit) begin
                // Expected hit=1 means miss must be 0; expected hit=0 means miss must be 1.
                $display("FAIL: address 0x%02h miss status was %b, expected %b",
                         address, observed_miss, !expected_hit);
                $finish;
            end

            $display("Request: %s address=0x%02h write_data=0x%02h response_data=0x%02h",
                     is_write ? "WRITE" : "READ", address, write_data, resp_rdata);
        end
    endtask

    // Run a sequence of reads/writes and produce a waveform.
    initial begin
        $dumpfile("cache_wave.vcd"); // GTKWave waveform output file.
        $dumpvars(0, tb_cache_controller);

        reset = 1'b1;
        req_valid = 1'b0;
        req_addr = 8'd0;
        req_write = 1'b0;
        req_wdata = 8'd0;
        mem_rdata = 8'd0;
        mem_ready = 1'b0;
        mem_pending = 1'b0;
        pending_we = 1'b0;
        pending_addr = 8'd0;
        pending_wdata = 8'd0;

        repeat (2) @(negedge clk);
        reset = 1'b0;

        // First read of 0x14: expected miss and data 0x25.
        do_request(8'h14, 1'b0, 8'h00, 8'h25, 1'b0);

        // Second read of 0x14: expected hit and data 0x25.
        do_request(8'h14, 1'b0, 8'h00, 8'h25, 1'b1);

        // Read 0x24: same set, different tag; it should be filled in the other way.
        do_request(8'h24, 1'b0, 8'h00, 8'hA4, 1'b0);

        // Read 0x34: same set again; both ways are occupied, so replacement occurs.
        do_request(8'h34, 1'b0, 8'h00, 8'h5C, 1'b0);

        // Write 0x77 to address 0x24, which should still be present in one way.
        do_request(8'h24, 1'b1, 8'h77, 8'h00, 1'b1);

        // Read back 0x24; expected data is now 0x77.
        do_request(8'h24, 1'b0, 8'h00, 8'h77, 1'b1);

        $display("Simulation sequence completed.");
        #20;
        $finish;
    end

endmodule

`timescale 1ns/1ps

module cache_controller_tb;

    reg clk, reset;

    reg req_valid;
    wire req_ready;
    reg [7:0] req_addr;
    reg req_write;
    reg [7:0] req_wdata;

    wire resp_valid;
    wire [7:0] resp_rdata;
    wire hit, miss;

    wire mem_req, mem_we;
    wire [7:0] mem_addr, mem_wdata;
    reg [7:0] mem_rdata;
    reg mem_ready;

    // Main memory
    reg [7:0] main_memory [0:255];

    integer i;

    // Connect cache controller
    Cache_all dut (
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

    // Clock generation: 10 ns
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Initialize memory
    initial begin
        for (i = 0; i < 256; i = i + 1)
            main_memory[i] = i ^ 8'h5A;

        main_memory[8'h14] = 8'h25;
        main_memory[8'h24] = 8'hA4;
        main_memory[8'h34] = 8'h5C;
    end

    // Simple main memory model
    reg mem_pending;
    reg pending_we;
    reg [7:0] pending_addr;
    reg [7:0] pending_wdata;

    always @(posedge clk) begin

        mem_ready <= 0;

        if (reset) begin
            mem_pending <= 0;
        end

        else begin

            if (mem_req && !mem_pending) begin

                mem_pending  <= 1;
                pending_we   <= mem_we;
                pending_addr <= mem_addr;
                pending_wdata <= mem_wdata;

            end

            else if (mem_pending) begin

                if (pending_we)
                    main_memory[pending_addr] <= pending_wdata;
                else
                    mem_rdata <= main_memory[pending_addr];

                mem_ready <= 1;
                mem_pending <= 0;

            end

        end
    end

    // Send request and check response
    task do_request;

        input [7:0] address;
        input is_write;
        input [7:0] write_data;
        input [7:0] expected_data;
        input expected_hit;

        integer timeout;
        reg seen_hit;
        reg seen_miss;

        begin

            seen_hit  = 0;
            seen_miss = 0;

            // Wait until cache is ready
            @(negedge clk);
            while (!req_ready)
                @(negedge clk);

            // Send request
            req_addr  = address;
            req_write = is_write;
            req_wdata = write_data;
            req_valid = 1;

            @(negedge clk);
            req_valid = 0;

            // Wait for response
            timeout = 0;

            while (!resp_valid && timeout < 100) begin

                if (hit)
                    seen_hit = 1;

                if (miss)
                    seen_miss = 1;

                @(negedge clk);
                timeout = timeout + 1;

            end

            // Capture final status
            if (hit)
                seen_hit = 1;

            if (miss)
                seen_miss = 1;

            // Timeout check
            if (!resp_valid) begin
                $display("FAIL: Timeout at address %h", address);
                $finish;
            end

            // Check read data
            if (!is_write && resp_rdata !== expected_data) begin
                $display("FAIL: Data mismatch at %h", address);
                $display("Received = %h, Expected = %h", resp_rdata, expected_data);
                $finish;
            end

            // Check hit status
            if (seen_hit !== expected_hit) begin
                $display("FAIL: Hit error at address %h", address);
                $finish;
            end

            // Check miss status
            if (seen_miss !== !expected_hit) begin
                $display("FAIL: Miss error at address %h", address);
                $finish;
            end

            $display("PASS: %s Addr=%h Data=%h Hit=%b Miss=%b", is_write ? "WRITE" : "READ", address, resp_rdata, seen_hit, seen_miss);

        end
    endtask

    // Test sequence
    initial begin

        $dumpfile("cache_waveform.vcd");
        $dumpvars(0, cache_controller_tb);

        // Initial values
        reset = 1;
        req_valid = 0;
        req_addr = 0;
        req_write = 0;
        req_wdata = 0;

        mem_rdata = 0;
        mem_ready = 0;
        mem_pending = 0;

        pending_we = 0;
        pending_addr = 0;
        pending_wdata = 0;

        // Reset cache
        repeat (2) @(negedge clk);
        reset = 0;

        // Test 1: Read miss
        do_request(8'h14, 0, 8'h00, 8'h25, 0);

        // Test 2: Read hit
        do_request(8'h14, 0, 8'h00, 8'h25, 1);

        // Test 3: Fill second way
        do_request(8'h24, 0, 8'h00, 8'hA4, 0);

        // Test 4: Replacement
        do_request(8'h34, 0, 8'h00, 8'h5C, 0);

        // Test 5: Write hit
        do_request(8'h24, 1, 8'h77, 8'h00, 1);

        // Test 6: Read after write
        do_request(8'h24, 0, 8'h00, 8'h77, 1);

        $display("--------------------------------");
        $display("All tests completed successfully!");
        $display("--------------------------------");

        #20;
        $finish;

    end

endmodule
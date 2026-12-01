`timescale 1ns/1ps
module Cache_all (
    input clk,
    input reset,

    input req_valid,
    output req_ready,
    input [7:0] req_addr,
    input req_write,
    input [7:0] req_wdata,

    output reg resp_valid,
    output reg [7:0] resp_rdata,
    output reg hit,
    output reg miss,

    output reg mem_req,
    output reg mem_we,
    output reg [7:0] mem_addr,
    output reg [7:0] mem_wdata,
    input [7:0] mem_rdata,
    input mem_ready
);

    // FSM States
    parameter IDLE     = 3'b000;
    parameter LOOKUP   = 3'b001;
    parameter MEM_READ = 3'b010;
    parameter FILL     = 3'b011;
    parameter MEM_WRITE= 3'b100;
    parameter RESP     = 3'b101;

    reg [2:0] state;

    // Cache storage: 4 sets and 2 ways
    reg [7:0] data_array [0:3][0:1];
    reg [5:0] tag_array  [0:3][0:1];
    reg valid_array [0:3][0:1];

    // Replacement bit for each set
    reg replace_way [0:3];

    // Store CPU request
    reg [7:0] saved_addr;
    reg saved_write;
    reg [7:0] saved_wdata;

    // Address division
    wire [5:0] tag;
    wire [1:0] index;

    assign tag   = saved_addr[7:2];
    assign index = saved_addr[1:0];

    // Check both ways
    wire hit_way0;
    wire hit_way1;
    wire cache_hit;

    assign hit_way0 = valid_array[index][0] && (tag_array[index][0] == tag);

    assign hit_way1 = valid_array[index][1] && (tag_array[index][1] == tag);

    assign cache_hit = hit_way0 || hit_way1;

    // Data from the matching way
    wire [7:0] hit_data;

    assign hit_data = hit_way0 ? data_array[index][0] : data_array[index][1];

    // Select way for new cache entry
    wire fill_way;

    assign fill_way = !valid_array[index][0] ? 1'b0 : !valid_array[index][1] ? 1'b1 : replace_way[index];

    // Cache can accept request only in IDLE
    assign req_ready = (state == IDLE);

    integer i, j;

    // Main controller
    always @(posedge clk) begin

        if (reset) begin

            state      <= IDLE;
            saved_addr <= 0;
            saved_write<= 0;
            saved_wdata<= 0;

            resp_valid <= 0;
            resp_rdata <= 0;
            hit        <= 0;
            miss       <= 0;

            mem_req    <= 0;
            mem_we     <= 0;
            mem_addr   <= 0;
            mem_wdata  <= 0;

            // Clear valid bits and replacement bits
            for (i = 0; i < 4; i = i + 1) begin
                replace_way[i] <= 0;

                for (j = 0; j < 2; j = j + 1) begin
                    valid_array[i][j] <= 0;
                end
            end

        end else begin

            // Default output values
            resp_valid <= 0;
            hit        <= 0;
            miss       <= 0;

            case (state)

                // Accept CPU request
                IDLE: begin
                    mem_req <= 0;

                    if (req_valid) begin
                        saved_addr  <= req_addr;
                        saved_write <= req_write;
                        saved_wdata <= req_wdata;

                        state <= LOOKUP;
                    end
                end

                // Check cache
                LOOKUP: begin

                    if (cache_hit) begin

                        hit <= 1;

                        if (saved_write) begin

                            // Update cache data
                            if (hit_way0)
                                data_array[index][0] <= saved_wdata;
                            else
                                data_array[index][1] <= saved_wdata;

                            // Write data to main memory also
                            mem_req   <= 1;
                            mem_we    <= 1;
                            mem_addr  <= saved_addr;
                            mem_wdata <= saved_wdata;

                            state <= MEM_WRITE;

                        end else begin

                            // Read hit
                            resp_rdata <= hit_data;
                            state <= RESP;

                        end

                    end else begin

                        miss <= 1;

                        // Read from main memory
                        mem_req  <= 1;
                        mem_we   <= 0;
                        mem_addr <= saved_addr;

                        state <= MEM_READ;

                    end
                end

                // Wait for memory read
                MEM_READ: begin

                    if (mem_ready) begin

                        mem_req <= 0;

                        // Save data for read miss
                        if (!saved_write)
                            resp_rdata <= mem_rdata;

                        state <= FILL;

                    end
                end

                // Store data in cache
                FILL: begin

                    // Fill selected way
                    data_array[index][fill_way] <=
                        saved_write ? saved_wdata : resp_rdata;

                    tag_array[index][fill_way] <= tag;
                    valid_array[index][fill_way] <= 1;

                    // Update replacement bit only when both ways were valid
                    if (valid_array[index][0] &&
                        valid_array[index][1]) begin

                        replace_way[index] <= ~replace_way[index];

                    end

                    if (saved_write) begin

                        // Write-through after write miss
                        mem_req   <= 1;
                        mem_we    <= 1;
                        mem_addr  <= saved_addr;
                        mem_wdata <= saved_wdata;

                        state <= MEM_WRITE;

                    end else begin

                        state <= RESP;

                    end
                end

                // Wait for memory write
                MEM_WRITE: begin

                    if (mem_ready) begin
                        mem_req <= 0;
                        state <= RESP;
                    end

                end

                // Send response to CPU
                RESP: begin

                    resp_valid <= 1;
                    state <= IDLE;

                end

                default: begin
                    state <= IDLE;
                    mem_req <= 0;
                end

            endcase
        end
    end

endmodule
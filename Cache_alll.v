`timescale 1ns/1ps

// -----------------------------------------------------------------------------
// Module: cache_controller
// Purpose: A small 2-way set-associative cache controller.
// Language: Verilog-2001
//
// Configuration:
//   - 8-bit address
//   - 8-bit data (one byte per cache line)
//   - 4 sets, 2 ways per set (8 total cache lines)
//   - 6-bit tag = address[7:2]
//   - 2-bit set index = address[1:0]
//   - Write-through + write-allocate
//   - Alternating victim selection, one replacement bit per set
//
// Memory interface:
//   The external memory model accepts mem_req and responds with mem_ready.
//   A read request uses mem_we=0; a write request uses mem_we=1.
//   The controller holds mem_req high until mem_ready is observed.
// -----------------------------------------------------------------------------

module Cache_all (
    input  wire       clk,          // Clock: state and storage updates occur on clock edges.
    input  wire       reset,        // Active-high synchronous reset.

    input  wire       req_valid,    // CPU asserts this when a request is available.
    output wire       req_ready,    // Cache asserts this when it can accept a new request.
    input  wire [7:0] req_addr,     // 8-bit byte address requested by the CPU.
    input  wire       req_write,    // 0 = read request; 1 = write request.
    input  wire [7:0] req_wdata,    // Byte the CPU wants to write (used for writes).

    output reg        resp_valid,   // One-cycle indication that a response is available.
    output reg  [7:0] resp_rdata,   // Data returned to the CPU for a read.
    output reg        hit,          // Set for a completed cache-hit request.
    output reg        miss,         // Set for a request that needed main-memory access.

    output reg        mem_req,      // Request to external main memory.
    output reg        mem_we,       // 0 = memory read; 1 = memory write.
    output reg  [7:0] mem_addr,     // Address for the external memory operation.
    output reg  [7:0] mem_wdata,    // Data sent to memory for a write.
    input  wire [7:0] mem_rdata,    // Data returned by memory for a read.
    input  wire       mem_ready     // Memory asserts this when its operation completes.
);

    // -------------------------------------------------------------------------
    // 1. State encoding.
    // IDLE accepts a request; LOOKUP checks the cache; MEM_* handles memory;
    // RESP presents a response to the CPU.
    // -------------------------------------------------------------------------
    localparam [2:0] IDLE     = 3'd0;
    localparam [2:0] LOOKUP   = 3'd1;
    localparam [2:0] MEM_READ = 3'd2;
    localparam [2:0] MEM_WRITE= 3'd3;
    localparam [2:0] FILL     = 3'd4;
    localparam [2:0] RESP     = 3'd5;

    reg [2:0] state;              // Current FSM state.
    reg [2:0] next_state;         // Next FSM state, calculated combinationally.

    // -------------------------------------------------------------------------
    // 2. Cache storage.
    // The first array index is the set (0..3); the second is the way (0..1).
    // Data and tag entries at the same set/way describe the same memory byte.
    // -------------------------------------------------------------------------
    reg [7:0] data_array [0:3][0:1]; // Eight cached bytes, each 8 bits wide.
    reg [5:0] tag_array  [0:3][0:1]; // Eight 6-bit tags.
    reg       valid_array[0:3][0:1]; // One valid bit for each cache line.
    reg       replace_way[0:3];      // One victim-selection bit for each set.

    // -------------------------------------------------------------------------
    // 3. Request registers.
    // A request is copied into these registers when accepted, so the CPU can
    // change its input wires later without changing the request being handled.
    // -------------------------------------------------------------------------
    reg [7:0] saved_addr;       // Address of the request currently being processed.
    reg       saved_write;      // Read/write type of the saved request.
    reg [7:0] saved_wdata;      // Write data belonging to the saved request.

    // -------------------------------------------------------------------------
    // 4. Address fields.
    // Each cache line stores one byte, so there is no byte-offset field.
    // -------------------------------------------------------------------------
    wire [5:0] req_tag   = saved_addr[7:2]; // Upper six address bits are the tag.
    wire [1:0] req_index = saved_addr[1:0]; // Lower two bits select one of four sets.

    // -------------------------------------------------------------------------
    // 5. Lookup signals.
    // A way hits only when it is valid AND its tag matches the requested tag.
    // -------------------------------------------------------------------------
    wire hit_way0 = valid_array[req_index][0] &&
                    (tag_array[req_index][0] == req_tag); // Match in Way 0.

    wire hit_way1 = valid_array[req_index][1] &&
                    (tag_array[req_index][1] == req_tag); // Match in Way 1.

    wire cache_hit = hit_way0 || hit_way1; // Either way can satisfy the request.

    wire [7:0] hit_data = hit_way0 ? data_array[req_index][0] :
                                    data_array[req_index][1]; // Select hit data.

    // The CPU can submit a request only when the controller is idle.
    assign req_ready = (state == IDLE);

    integer s; // Loop variable used for reset initialization.
    integer w; // Loop variable used for reset initialization.

    // -------------------------------------------------------------------------
    // 6. Sequential FSM and storage updates.
    // Reset is synchronous and active high: reset is checked at posedge clk.
    // -------------------------------------------------------------------------
    always @(posedge clk) begin
        if (reset) begin
            state      <= IDLE; // Return the controller to its idle state.
            saved_addr <= 8'd0; // Clear saved request address.
            saved_write<= 1'b0; // Default saved operation to read.
            saved_wdata<= 8'd0; // Clear saved write data.
            resp_valid <= 1'b0; // No response is valid during reset.
            resp_rdata <= 8'd0; // Clear response data.
            hit        <= 1'b0; // Clear status outputs.
            miss       <= 1'b0;
            mem_req    <= 1'b0; // No memory transaction during reset.
            mem_we     <= 1'b0;
            mem_addr   <= 8'd0;
            mem_wdata  <= 8'd0;

            // Invalidate all cache lines and initialize each replacement bit.
            for (s = 0; s < 4; s = s + 1) begin
                replace_way[s] <= 1'b0; // First replacement in each set chooses Way 0.
                for (w = 0; w < 2; w = w + 1) begin
                    valid_array[s][w] <= 1'b0; // No cache entry is valid after reset.
                    // Data and tag arrays need not be reset because valid=0
                    // prevents their contents from being used for a cache hit.
                end
            end
        end else begin
            // Default pulse outputs low unless a state explicitly asserts them.
            resp_valid <= 1'b0;
            hit        <= 1'b0;
            miss       <= 1'b0;

            case (state)

                // -------------------------------------------------------------
                // IDLE: accept a new CPU request.
                // -------------------------------------------------------------
                IDLE: begin
                    mem_req <= 1'b0; // Ensure no old memory request remains active.
                    if (req_valid) begin
                        saved_addr  <= req_addr;  // Latch requested address.
                        saved_write <= req_write; // Latch read/write command.
                        saved_wdata <= req_wdata; // Latch CPU write data.
                        state <= LOOKUP;          // Examine the selected cache set.
                    end
                end

                // -------------------------------------------------------------
                // LOOKUP: inspect both ways in the selected set.
                // -------------------------------------------------------------
                LOOKUP: begin
                    if (cache_hit) begin
                        hit <= 1'b1; // Record that this request was a cache hit.

                        if (saved_write) begin
                            // Write-through hit: update the cached byte now.
                            if (hit_way0)
                                data_array[req_index][0] <= saved_wdata;
                            else
                                data_array[req_index][1] <= saved_wdata;

                            // Also request a write to main memory.
                            mem_req   <= 1'b1;
                            mem_we    <= 1'b1;
                            mem_addr  <= saved_addr;
                            mem_wdata <= saved_wdata;
                            state     <= MEM_WRITE;
                        end else begin
                            // Read hit: return the selected cache byte.
                            resp_rdata <= hit_data;
                            state      <= RESP;
                        end
                    end else begin
                        miss <= 1'b1; // Neither valid way has the requested tag.

                        if (saved_write) begin
                            // Write-allocate: first read the old byte/line from
                            // memory, then replace it with the CPU's new byte.
                            mem_req  <= 1'b1;
                            mem_we   <= 1'b0; // Memory read.
                            mem_addr <= saved_addr;
                            state    <= MEM_READ;
                        end else begin
                            // Read miss: fetch the requested byte from memory.
                            mem_req  <= 1'b1;
                            mem_we   <= 1'b0; // Memory read.
                            mem_addr <= saved_addr;
                            state    <= MEM_READ;
                        end
                    end
                end

                // -------------------------------------------------------------
                // MEM_READ: wait until the external memory returns read data.
                // -------------------------------------------------------------
                MEM_READ: begin
                    if (mem_ready) begin
                        mem_req <= 1'b0; // Memory has completed the read.
                        if (saved_write) begin
                            // For a write miss, the fetched value is not the
                            // final CPU write value. Fill uses saved_wdata.
                            state <= FILL;
                        end else begin
                            // For a read miss, return the fetched byte and fill.
                            resp_rdata <= mem_rdata;
                            state <= FILL;
                        end
                    end
                end

                // -------------------------------------------------------------
                // FILL: install the requested address in an available way.
                // Prefer an invalid way; if both are valid, use replacement bit.
                // -------------------------------------------------------------
                FILL: begin
                    if (!valid_array[req_index][0]) begin
                        data_array[req_index][0] <= saved_write ? saved_wdata : resp_rdata;
                        tag_array[req_index][0]  <= req_tag;
                        valid_array[req_index][0] <= 1'b1;
                    end else if (!valid_array[req_index][1]) begin
                        data_array[req_index][1] <= saved_write ? saved_wdata : resp_rdata;
                        tag_array[req_index][1]  <= req_tag;
                        valid_array[req_index][1] <= 1'b1;
                    end else if (replace_way[req_index] == 1'b0) begin
                        data_array[req_index][0] <= saved_write ? saved_wdata : resp_rdata;
                        tag_array[req_index][0]  <= req_tag;
                        valid_array[req_index][0] <= 1'b1;
                        replace_way[req_index] <= 1'b1; // Next full-set replacement picks Way 1.
                    end else begin
                        data_array[req_index][1] <= saved_write ? saved_wdata : resp_rdata;
                        tag_array[req_index][1]  <= req_tag;
                        valid_array[req_index][1] <= 1'b1;
                        replace_way[req_index] <= 1'b0; // Next full-set replacement picks Way 0.
                    end

                    if (saved_write) begin
                        // Complete write-allocate by writing the CPU's new data
                        // to main memory (write-through policy).
                        mem_req   <= 1'b1;
                        mem_we    <= 1'b1;
                        mem_addr  <= saved_addr;
                        mem_wdata <= saved_wdata;
                        state     <= MEM_WRITE;
                    end else begin
                        // A read miss is complete after the fill.
                        state <= RESP;
                    end
                end

                // -------------------------------------------------------------
                // MEM_WRITE: hold the memory request until memory says done.
                // -------------------------------------------------------------
                MEM_WRITE: begin
                    if (mem_ready) begin
                        mem_req <= 1'b0; // Deassert request after completion.
                        state   <= RESP;
                    end
                end

                // -------------------------------------------------------------
                // RESP: present one response-valid pulse, then return to IDLE.
                // -------------------------------------------------------------
                RESP: begin
                    resp_valid <= 1'b1; // CPU can sample resp_rdata this cycle.
                    state <= IDLE;      // Ready for a later request.
                end

                default: begin
                    state <= IDLE; // Recover to a known state if state is corrupted.
                    mem_req <= 1'b0;
                end
            endcase
        end
    end

endmodule


`timescale 1ns/1ps
// `timescale defines the simulation time unit and precision.
// 1ns = one simulation time unit.
// 1ps = the smallest simulation precision.

// ============================================================
// MODULE: cache_controller
//
// This module controls the operation of our cache.
//
// Cache configuration:
//   Address width = 8 bits
//   Data width    = 8 bits
//   Number of sets = 4
//   Number of ways = 2
//
// This controller communicates with:
//   1. CPU/request source
//   2. cache_storage.v
//   3. Main memory model in the testbench
//
// Write policy:
//   Write-through: a CPU write also updates main memory.
//   Write-allocate: a write miss allocates/updates a cache line.
// ============================================================

module cache_controller (

    // --------------------------------------------------------
    // CLOCK AND RESET INPUTS
    // --------------------------------------------------------

    input wire clk,
    // The clock controls when sequential logic changes.
    // The FSM updates its state on each rising edge of clk.

    input wire reset,
    // When reset is 1 at a rising clock edge, the controller
    // returns to its initial state and clears control outputs.


    // --------------------------------------------------------
    // CPU REQUEST INTERFACE
    // These signals carry a request from the CPU to the cache.
    // --------------------------------------------------------

    input wire req_valid,
    // CPU sets req_valid = 1 when it has a request to process.
    // The request is accepted when req_valid and req_ready
    // are both high at the active clock edge.

    output wire req_ready,
    // Controller sets req_ready = 1 while it is in IDLE.
    // This tells the CPU that a new request can be accepted.

    input wire [7:0] req_addr,
    // The 8-bit address that the CPU wants to read or write.
    // Example: req_addr = 8'd10 means decimal address 10.

    input wire req_write,
    // Selects the operation:
    // 0 = read data from the requested address.
    // 1 = write new data to the requested address.

    input wire [7:0] req_wdata,
    // The 8-bit data supplied by the CPU for a write request.
    // This input is ignored for a read request.


    // --------------------------------------------------------
    // CPU RESPONSE INTERFACE
    // These signals tell the CPU that a request has completed.
    // --------------------------------------------------------

    output reg resp_valid,
    // Becomes 1 when the controller reaches RESP.
    // It indicates that the current request has completed.

    output reg [7:0] resp_rdata,
    // Contains the byte returned by a read request.
    // For a read hit, data comes from the cache.
    // For a read miss, data comes from main memory.

    output reg hit,
    // A one-clock-cycle pulse indicates that the lookup hit.

    output reg miss,
    // A one-clock-cycle pulse indicates that the lookup missed.


    // --------------------------------------------------------
    // MAIN MEMORY INTERFACE
    // The controller uses these signals to request memory work.
    // --------------------------------------------------------

    output reg mem_req,
    // Set to 1 when the controller requests a memory operation.
    // The request stays active until mem_ready indicates completion.

    output reg mem_we,
    // Selects the memory operation:
    // 0 = read from memory.
    // 1 = write to memory.

    output reg [7:0] mem_addr,
    // Address at which main memory must perform the operation.

    output reg [7:0] mem_wdata,
    // Byte to be written into main memory when mem_we = 1.

    input wire [7:0] mem_rdata,
    // Byte returned by main memory for a read request.

    input wire mem_ready
    // Memory sets mem_ready = 1 when its current operation finishes.
    // The testbench provides this signal in our simulation.
);


// ============================================================
// 1. FSM STATE DEFINITIONS
// ============================================================

// The FSM means Finite State Machine.
// It divides the cache operation into smaller steps.
//
// We have six states. Three bits can represent up to eight
// different values, so a 3-bit register is sufficient.

localparam [2:0] IDLE      = 3'd0;
// IDLE: Wait for a new CPU request.

localparam [2:0] LOOKUP    = 3'd1;
// LOOKUP: Check whether the requested address is in the cache.

localparam [2:0] MEM_READ  = 3'd2;
// MEM_READ: Wait for main memory to return data.

localparam [2:0] MEM_WRITE = 3'd3;
// MEM_WRITE: Wait for main memory to finish a write.

localparam [2:0] FILL      = 3'd4;
// FILL: Send data to cache storage so a cache line can be filled.

localparam [2:0] RESP      = 3'd5;
// RESP: Inform the CPU that the operation has completed.


// Stores the current FSM state.
// For example, state = LOOKUP means the FSM is checking the cache.
reg [2:0] state;


// ============================================================
// 2. SAVE THE CPU REQUEST
// ============================================================

// A CPU input might change after a request is accepted.
// Therefore, we save the request in registers and use these
// saved values until the current operation is complete.

reg [7:0] saved_addr;
// Saves the address of the request being processed.

reg saved_write;
// Saves whether the operation is a read (0) or write (1).

reg [7:0] saved_wdata;
// Saves the data supplied by the CPU for a write request.


// ============================================================
// 3. SIGNALS FOR COMMUNICATING WITH cache_storage.v
// ============================================================

// cache_storage.v contains the data array, tag array, valid bits,
// replacement logic, and the logic that detects a cache hit.
// The signals below connect this controller to that module.

wire cache_hit;
// Becomes 1 when the saved address is present in either way.

wire [7:0] cache_hit_data;
// Contains the cached byte if cache_hit = 1.

wire hit_way0;
// Indicates that the requested address matches Way 0.

wire hit_way1;
// Indicates that the requested address matches Way 1.

reg cache_write_en;
// When asserted, asks cache_storage to update or fill a line.
// This is a control signal, not the cache data itself.

reg [7:0] cache_write_addr;
// Address of the cache line that must be updated.

reg [7:0] cache_write_data;
// Byte that must be stored in the cache.


// ============================================================
// 4. INSTANTIATE cache_storage.v
// ============================================================

// Module instantiation connects two separate Verilog modules.
//
// cache_storage = module name defined in cache_storage.v
// cache_storage_inst = instance name used in this module
//
// The controller sends an address to the storage module.
// The storage module returns cache_hit and cache_hit_data.
// The controller also sends write commands to update the cache.

Cache_Storage cache_storage_inst (

    .clk         (clk),
    // Both modules use the same clock.

    .reset       (reset),
    // Both modules receive the same reset signal.

    .lookup_addr (saved_addr),
    // Ask the storage module to check the saved CPU address.

    .cache_hit   (cache_hit),
    // Receive the result of the tag and valid-bit comparison.

    .hit_data    (cache_hit_data),
    // Receive the byte stored in the matching cache line.

    .hit_way0    (hit_way0),
    // Receive the Way 0 match indication.

    .hit_way1    (hit_way1),
    // Receive the Way 1 match indication.

    .write_en    (cache_write_en),
    // Send the command to update/fill a cache line.

    .write_addr  (cache_write_addr),
    // Send the address to update.

    .write_data  (cache_write_data)
    // Send the byte to store.
);


// ============================================================
// 5. REQUEST HANDSHAKE
// ============================================================

// The controller is ready for a new request only in IDLE.
//
// When state == IDLE, req_ready becomes 1.
// The CPU should provide req_valid = 1 at a rising clock edge
// while req_ready = 1 for the request to be accepted.

assign req_ready = (state == IDLE);


// ============================================================
// 6. MAIN SEQUENTIAL FSM
// ============================================================

// always @(posedge clk) means this block runs on every rising
// edge of the clock.
//
// Nonblocking assignments (<=) are used for sequential logic.
// They schedule register updates at the end of the current
// simulation time step.

always @(posedge clk) begin

    // --------------------------------------------------------
    // RESET SECTION
    // --------------------------------------------------------

    if (reset) begin

        // Start in the state that waits for CPU requests.
        state <= IDLE;

        // Clear saved request information.
        saved_addr  <= 8'd0;
        saved_write <= 1'b0;
        saved_wdata <= 8'd0;

        // Clear CPU response signals.
        resp_valid <= 1'b0;
        resp_rdata <= 8'd0;

        // Clear hit and miss indicators.
        hit  <= 1'b0;
        miss <= 1'b0;

        // Clear main memory control signals.
        mem_req   <= 1'b0;
        mem_we    <= 1'b0;
        mem_addr  <= 8'd0;
        mem_wdata <= 8'd0;

        // Clear cache update control signals.
        cache_write_en   <= 1'b0;
        cache_write_addr <= 8'd0;
        cache_write_data <= 8'd0;

    end else begin

        // ----------------------------------------------------
        // DEFAULT OUTPUT VALUES
        // ----------------------------------------------------

        // These signals are pulses, so make them low by default.
        // A state below can set them high for a clock cycle.
        resp_valid     <= 1'b0;
        hit            <= 1'b0;
        miss           <= 1'b0;
        cache_write_en <= 1'b0;

        // Use the current FSM state to decide what happens next.
        case (state)


            // =================================================
            // STATE 1: IDLE
            // =================================================

            IDLE: begin

                // No memory transaction is requested while idle.
                mem_req <= 1'b0;

                // Check whether the CPU is presenting a request.
                if (req_valid) begin

                    // Save the address before moving to another state.
                    saved_addr <= req_addr;

                    // Save whether this request is a read or write.
                    saved_write <= req_write;

                    // Save the write byte in case this is a write.
                    saved_wdata <= req_wdata;

                    // Move to LOOKUP to check the cache.
                    state <= LOOKUP;
                end

                // If req_valid = 0, remain in IDLE.
            end


            // =================================================
            // STATE 2: LOOKUP
            // =================================================

            LOOKUP: begin

                // cache_hit comes from cache_storage.v.
                // It checks valid bits and compares the tags.

                if (cache_hit) begin

                    // Report that this request found its data
                    // in the cache. The default assignment above
                    // makes this a one-cycle pulse.
                    hit <= 1'b1;

                    // Determine whether this is a read or a write.
                    if (saved_write) begin

                        // -------------------------------------
                        // WRITE HIT
                        // -------------------------------------

                        // Ask cache storage to update the cached byte.
                        cache_write_en <= 1'b1;

                        // Identify the address to update.
                        cache_write_addr <= saved_addr;

                        // Store the new byte supplied by the CPU.
                        cache_write_data <= saved_wdata;

                        // WRITE-THROUGH:
                        // Also start a write to main memory.
                        mem_req <= 1'b1;
                        mem_we  <= 1'b1;

                        // Send the saved address to memory.
                        mem_addr <= saved_addr;

                        // Send the CPU's new byte to memory.
                        mem_wdata <= saved_wdata;

                        // Wait for main memory to finish the write.
                        state <= MEM_WRITE;

                    end else begin

                        // -------------------------------------
                        // READ HIT
                        // -------------------------------------

                        // Read the byte directly from cache storage.
                        resp_rdata <= cache_hit_data;

                        // No main-memory access is needed.
                        // Move to RESP to notify the CPU.
                        state <= RESP;

                    end

                end else begin

                    // -----------------------------------------
                    // CACHE MISS
                    // -----------------------------------------

                    // Report that the requested address was absent.
                    miss <= 1'b1;

                    // Start a read from main memory.
                    mem_req <= 1'b1;

                    // mem_we = 0 means memory read.
                    mem_we <= 1'b0;

                    // Tell memory which address to read.
                    mem_addr <= saved_addr;

                    // Wait until the memory read completes.
                    state <= MEM_READ;

                end
            end


            // =================================================
            // STATE 3: MEM_READ
            // =================================================

            MEM_READ: begin

                // Stay in this state until memory reports completion.
                if (mem_ready) begin

                    // The read transaction has completed.
                    // Deassert the request to avoid starting it again.
                    mem_req <= 1'b0;

                    // Was this original CPU request a write?
                    if (saved_write) begin

                        // -------------------------------------
                        // WRITE MISS
                        // -------------------------------------

                        // The requested address was not cached.
                        // We will allocate the line using the CPU's
                        // new write data in the FILL state.
                        state <= FILL;

                    end else begin

                        // -------------------------------------
                        // READ MISS
                        // -------------------------------------

                        // Save the byte returned by main memory.
                        resp_rdata <= mem_rdata;

                        // Next, send this byte to cache storage.
                        state <= FILL;

                    end
                end

                // If mem_ready = 0, stay in MEM_READ.
            end


            // =================================================
            // STATE 4: FILL
            // =================================================

            FILL: begin

                // Tell cache storage to insert or update a cache line.
                // cache_storage performs the actual array write on
                // a rising clock edge after seeing write_en.
                cache_write_en <= 1'b1;

                // The line corresponds to the saved CPU address.
                cache_write_addr <= saved_addr;

                // Choose which data should be placed in the cache.
                if (saved_write) begin

                    // Write miss: store the new byte from the CPU.
                    cache_write_data <= saved_wdata;

                end else begin

                    // Read miss: store the byte fetched from memory.
                    cache_write_data <= resp_rdata;

                end

                // A write miss must also update main memory.
                if (saved_write) begin

                    // Start a memory write for the new CPU byte.
                    mem_req <= 1'b1;
                    mem_we  <= 1'b1;

                    // Send the original request address and data.
                    mem_addr  <= saved_addr;
                    mem_wdata <= saved_wdata;

                    // Wait for the memory write to finish.
                    state <= MEM_WRITE;

                end else begin

                    // Read miss: the fetched byte has been scheduled
                    // for insertion into the cache.
                    // Now return the response to the CPU.
                    state <= RESP;

                end
            end


            // =================================================
            // STATE 5: MEM_WRITE
            // =================================================

            MEM_WRITE: begin

                // Wait until memory acknowledges completion.
                if (mem_ready) begin

                    // Deassert memory request after completion.
                    mem_req <= 1'b0;

                    // Move to the response state.
                    state <= RESP;

                end

                // If mem_ready = 0, remain in MEM_WRITE.
            end


            // =================================================
            // STATE 6: RESP
            // =================================================

            RESP: begin

                // Tell the CPU the current operation has completed.
                // Read data is available in resp_rdata for read requests.
                resp_valid <= 1'b1;

                // Return to IDLE so another request can be accepted.
                state <= IDLE;

            end


            // =================================================
            // DEFAULT / SAFETY CASE
            // =================================================

            default: begin

                // If the FSM reaches an unexpected state,
                // return to IDLE and cancel the memory request.
                state   <= IDLE;
                mem_req <= 1'b0;

            end

        endcase
    end
end

endmodule

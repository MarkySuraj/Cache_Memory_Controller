
`timescale 1ns/1ps

// ============================================================
// File: cache_storage.v
// Purpose: Stores cache lines and checks for cache hits.
//
// Configuration:
// Address = 8 bits
// Data    = 8 bits
// Sets    = 4
// Ways    = 2
// Tag     = address[7:2] (6 bits)
// Index   = address[1:0] (2 bits)
// ============================================================

module Cache_Storage (
    input  wire       clk,          // System clock
    input  wire       reset,        // Active-high reset

    input  wire [7:0] lookup_addr,  // Address to search in cache
    output wire       cache_hit,    // 1 if address is found
    output wire [7:0] hit_data,     // Data from matching cache line
    output wire       hit_way0,     // Match found in Way 0
    output wire       hit_way1,     // Match found in Way 1

    input  wire       write_en,     // Enable cache update/fill
    input  wire [7:0] write_addr,   // Address to update
    input  wire [7:0] write_data    // Byte to store
);

    // Cache arrays: four sets, with two ways per set.
    reg [7:0] data_array  [0:3][0:1]; // Cached data
    reg [5:0] tag_array   [0:3][0:1]; // Stored address tags
    reg       valid_array [0:3][0:1]; // 0 = line is empty

    // Selects the next victim way for each set.
    // This is alternating replacement, not true LRU.
    reg replace_way [0:3];

    // Split lookup address into tag and set index.
    wire [5:0] lookup_tag = lookup_addr[7:2];
    wire [1:0] lookup_index = lookup_addr[1:0];

    // Way 0 hits if it is valid and its tag matches.
    assign hit_way0 =
        valid_array[lookup_index][0] &&
        (tag_array[lookup_index][0] == lookup_tag);

    // Way 1 uses the same hit-detection rule.
    assign hit_way1 =
        valid_array[lookup_index][1] &&
        (tag_array[lookup_index][1] == lookup_tag);

    // A match in either way is a cache hit.
    assign cache_hit = hit_way0 || hit_way1;

    // Select the data from the matching way.
    // Ignore hit_data when cache_hit is 0.
    assign hit_data = hit_way0
                    ? data_array[lookup_index][0]
                    : data_array[lookup_index][1];

    // Split the address being written into tag and index.
    wire [5:0] write_tag = write_addr[7:2];
    wire [1:0] write_index = write_addr[1:0];

    integer s; // Set loop counter used during reset
    integer w; // Way loop counter used during reset

    // Cache updates occur on the rising clock edge.
    always @(posedge clk) begin
        if (reset) begin

            // Mark every line invalid during reset.
            for (s = 0; s < 4; s = s + 1) begin
                replace_way[s] <= 1'b0;

                for (w = 0; w < 2; w = w + 1) begin
                    valid_array[s][w] <= 1'b0;
                end
            end

        end else if (write_en) begin

            // Case 1: Address already exists in Way 0.
            if (valid_array[write_index][0] &&
                tag_array[write_index][0] == write_tag) begin

                data_array[write_index][0] <= write_data;

            // Case 2: Address already exists in Way 1.
            end else if (valid_array[write_index][1] &&
                         tag_array[write_index][1] == write_tag) begin

                data_array[write_index][1] <= write_data;

            // Case 3: Way 0 is empty, so use it.
            end else if (!valid_array[write_index][0]) begin

                data_array[write_index][0]  <= write_data;
                tag_array[write_index][0]   <= write_tag;
                valid_array[write_index][0] <= 1'b1;

            // Case 4: Way 1 is empty, so use it.
            end else if (!valid_array[write_index][1]) begin

                data_array[write_index][1]  <= write_data;
                tag_array[write_index][1]   <= write_tag;
                valid_array[write_index][1] <= 1'b1;

            // Case 5: Both ways are occupied.
            // Replace Way 0 when replacement bit is 0.
            end else if (replace_way[write_index] == 1'b0) begin

                data_array[write_index][0]  <= write_data;
                tag_array[write_index][0]   <= write_tag;
                valid_array[write_index][0] <= 1'b1;

                // Next replacement in this set selects Way 1.
                replace_way[write_index] <= 1'b1;

            // Otherwise replace Way 1.
            end else begin

                data_array[write_index][1]  <= write_data;
                tag_array[write_index][1]   <= write_tag;
                valid_array[write_index][1] <= 1'b1;

                // Next replacement in this set selects Way 0.
                replace_way[write_index] <= 1'b0;
            end
        end
    end

endmodule

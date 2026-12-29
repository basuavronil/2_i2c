// asep_i2c_cmdid : command ID allocator for the I2C master side (Table 7-14: every
// write/read command gets an ID that is not currently in use). Take the offered ID
// with 'take'; return it with 'free' when the response arrives or times out.
module asep_i2c_cmdid (
  input  wire       clk, rst_n,
  output wire       id_valid,                  // id is free to use
  output reg  [7:0] id,
  input  wire       take,
  input  wire       free,
  input  wire [7:0] free_id
);
  reg [255:0] used;
  assign id_valid = !used[id];
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) begin used <= '0; id <= 8'd0; end
    else begin
      if (free) used[free_id] <= 1'b0;
      if (take && id_valid) used[id] <= 1'b1;
      if (take || !id_valid) id <= id + 8'd1;  // step past IDs in use
    end
endmodule

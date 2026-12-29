// Compile with: 0_common/*.sv 2_i2c/*.sv
// Icarus: iverilog -g2012 -s tb_asep_i2c_cmdid -o sim 0_common/*.sv 2_i2c/*.sv 2_i2c/tb/tb_asep_i2c_cmdid.sv && vvp sim
`timescale 1ns/1ps
module tb_asep_i2c_cmdid;
// ---- clock, checks and reference packet builder (same text in every testbench)
reg clk = 0, rst_n = 0;
integer errors = 0, checks = 0;
always #5 clk = ~clk;
initial begin #(20_000_000); $display("FAIL: timeout"); $fatal; end

task tick(input integer n); repeat (n) @(posedge clk); endtask
task reset; begin rst_n = 0; tick(4); rst_n <= 1; tick(2); end endtask
task ck(input [255:0] name, input [159:0] got, input [159:0] exp);
  begin
    checks = checks + 1;
    if (got !== exp) begin errors = errors + 1; $display("%0t MISMATCH %0s: got %0h expected %0h", $time, name, got, exp); end
  end
endtask
task finish_tb(input integer extra);
  begin
    errors = errors + extra;
    if (errors == 0) $display("PASS");
    else             $display("FAIL errors=%0d", errors);
    $finish;
  end
endtask

// ---- reference packet: pk[0..pn-1]
reg [7:0] pk [0:131071]; integer pn = 0; integer mhb = 1;
// IEEE 802.3 CRC32, right-shifting form
function [31:0] ref_crc(input integer from, input integer to);
  reg [31:0] c; integer i, k;
  begin
    c = 32'hFFFFFFFF;
    for (i = from; i <= to; i = i + 1) begin
      c = c ^ {24'h0, pk[i]};
      for (k = 0; k < 8; k = k + 1) c = c[0] ? (c >> 1) ^ 32'hEDB88320 : (c >> 1);
    end
    ref_crc = ~c;
  end
endfunction
task b(input [7:0] v);   begin pk[pn] = v; pn = pn + 1; end endtask
task b2(input [15:0] v); begin b(v[15:8]); b(v[7:0]); end endtask
task b3(input [23:0] v); begin b(v[23:16]); b2(v[15:0]); end endtask
task b4(input [31:0] v); begin b2(v[31:16]); b2(v[15:0]); end endtask
task crc_from(input integer from); reg [31:0] c; begin c = ref_crc(from, pn - 1); b4(c); end endtask
task hdr(input [6:0] st, input fol, input [1:0] tsm, input [31:0] tsv);   // Tables 7-4 .. 7-7
  begin
    pn = 0; b({st, fol}); b({6'd0, tsm}); mhb = 1;
    if (tsm != 0) begin b4(tsv); mhb = 5; end
  end
endtask

  wire iv; wire [7:0] id; reg take = 0, free = 0; reg [7:0] fid = 0; reg [255:0] used = 0; integer k, n = 0, grants = 0; reg [7:0] live[$];
  asep_i2c_cmdid dut (.clk(clk), .rst_n(rst_n), .id_valid(iv), .id(id), .take(take), .free(free), .free_id(fid));
  initial begin
    reset;
    for (k = 0; k < 6000; k = k + 1) begin
      @(negedge clk); take = iv && ($urandom % 2); free = 0;
      if (take) begin ck("granted ID is not in use", used[id], 0); used[id] = 1; live.push_back(id); grants = grants + 1; end
      if (live.size() > 1 && $urandom % 3 == 0) begin fid = live.pop_front(); free = 1; used[fid] = 0; end
    end
    ck("allocator keeps going", grants > 1500, 1);
    // exhaust all 256 IDs: nothing may be offered
    @(negedge clk); free = 0; repeat (3000) begin take = iv; if (take) used[id] = 1; @(negedge clk); end
    ck("all in use", &used, 1); ck("no offer when exhausted", iv, 0);
    fid = 8'h5A; free = 1; used[8'h5A] = 0; @(negedge clk); free = 0; take = 0; while (!iv) @(negedge clk); ck("freed ID comes back", id, 8'h5A);
    finish_tb(0);
  end
endmodule

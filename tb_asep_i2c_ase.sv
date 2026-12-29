// Compile with: 0_common/*.sv 2_i2c/*.sv
// Icarus: iverilog -g2012 -s tb_asep_i2c_ase -o sim 0_common/*.sv 2_i2c/*.sv 2_i2c/tb/tb_asep_i2c_ase.sv && vvp sim
`timescale 1ns/1ps
// Tables 7-14 .. 7-30: every command of the three I2C modes
module tb_asep_i2c_ase;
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

  reg cv = 0, fol = 0; wire cr; reg [1:0] tsm = 0; reg [31:0] tsv = 0; wire mv, mr, ml, le; wire [31:0] md; wire [2:0] mc;
  wire pv, pr, pl, pe; wire [31:0] pd; wire [2:0] pc; integer nle = 0;
  tb_src src (clk, pv, pr, pd, pc, pl, pe);
  tb_sink #(.NAME("packet")) snk (clk, mv, mr, md, mc, ml, 1'b0);
  always @(posedge clk) if (rst_n && le) nle = nle + 1;
  task go;                                       // issue the command, then compare with pk[]
    integer q; begin
      for (q = 0; q < pn; q = q + 1) snk.ex(pk[q]); snk.ex_end(0);
      cv <= 1; @(posedge clk); while (!cr) @(posedge clk); cv <= 0; #1;
    end
  endtask
  task rh(input [6:0] st); begin fol = $urandom; tsm = $urandom; tsv = $urandom; hdr(st, fol, tsm, tsv); end endtask
  task drain; begin while (snk.left(0) > 0) tick(1); tick(5); end endtask
  reg [7:0] id, bm, sa; reg [1:0] mo; reg er, am, cok; reg [2:0] fm, ra; reg [4:0] ev; reg [15:0] of, len; reg [3:0] na; reg [5:0] ck_r;
  asep_i2c_ase dut (.clk(clk), .rst_n(rst_n), .c_valid(cv), .c_ready(cr), .c_follow(fol), .c_ts_mode(tsm), .c_ts(tsv), .c_cmd_id(id), .c_mode(mo), .c_err(er), .c_fmt(fm), .c_bm_data(ev[4]), .c_bm_nack(ev[3]),
    .c_bm_ack(ev[2]), .c_bm_stop(ev[1]), .c_bm_start(ev[0]), .c_bm_byte(bm), .c_addr_mode(am), .c_slave_addr(sa), .c_offset(of), .c_length(len),
    .c_rsp_ack(ra), .c_naddr(na), .c_clk_rate(ck_r), .c_cfg_ok(cok), .p_valid(pv), .p_ready(pr), .p_data(pd), .p_cnt(pc), .p_last(pl), .m_valid(mv), .m_ready(mr), .m_data(md), .m_cnt(mc), .m_last(ml), .len_err(le));
  integer k, i, n, nb; reg [7:0] v; reg fl [0:4095];
  task pay(input integer c); begin for (i = 0; i < c; i = i + 1) begin v = $urandom; b(v); src.put(v); end if (c > 0) src.fin(0); end endtask
  initial begin
    reset;
    for (k = 0; k < 360; k = k + 1) begin
      rh(7'h02); {id, bm, sa, er, am, cok, ra, ev, ck_r} = {$urandom, $urandom}; of = $urandom; len = $urandom % 70; na = $urandom; fm = 0; b(id);
      case (k % 9)
        0: begin mo = 2; b({1'b1, er, 1'b0, ev}); if (ev[4]) b(bm); end          // byte mode: no footer
        1: begin mo = 0; fm = 0; b({1'b0, er, 1'b0, 1'b0, am, 3'd0}); b(sa); b2(of); b2(len); pay(len); crc_from(0); end
        2: begin mo = 0; fm = 1; b({1'b0, er, 1'b0, 1'b0, am, 3'd1}); b(sa); b2(of); b2(len); crc_from(0); end
        3: begin mo = 0; fm = 2; b({1'b0, er, 1'b0, 1'b0, am, 3'd2}); b2(len); b(sa);   // Table 7-22, flag by flag
             for (i = 0; i < len + 3; i = i + 1) fl[i] = $urandom;               // slave, offs hi, offs lo, wdata0...
             nb = (len + 3 + 7) / 8; for (i = len + 3; i < nb*8; i = i + 1) fl[i] = 1;
             for (n = 0; n < nb; n = n + 1) begin
               for (i = 0; i < 8; i = i + 1) v[7-i] = fl[8*n+i]; b(v);
               if (n == nb-1) for (i = len + 3; i < nb*8; i = i + 1) v[7-(i % 8)] = 0; // unused bits offered as 0
               src.put(v);
             end src.fin(0); crc_from(0); end
        4: begin mo = 0; fm = 3; b({1'b0, er, 1'b0, 1'b0, am, 3'd3}); b2(len); b(sa); b({ra, 5'h1F}); pay(len); crc_from(0); end
        5: begin mo = 1; fm = 0; b({1'b0, er, 1'b1, 5'd0}); b({4'd0, na}); b({2'd0, ck_r}); pay(na); crc_from(0); end
        6: begin mo = 1; fm = 1; b({1'b0, er, 1'b1, 5'd1}); b({4'd0, na}); crc_from(0); end
        7: begin mo = 1; fm = 2; b({1'b0, er, 1'b1, 5'd2}); b({4'd0, na}); b({7'd0, cok}); crc_from(0); end
        8: begin mo = 1; fm = 3; b({1'b0, er, 1'b1, 5'd3}); b({4'd0, na}); b({2'd0, ck_r}); pay(na); crc_from(0); end
      endcase
      go; while (src.pk > 0) tick(1);
    end
    drain; ck("length errors", nle, 0);
    // payload that disagrees with the length field must be reported
    rh(7'h02); mo = 0; fm = 0; er = 0; am = 0; len = 5; b(id); b(8'h00); b(sa); b2(of); b2(len); pay(4); crc_from(0); go; drain; ck("short payload flagged", nle, 1);
    finish_tb(snk.errors);
  end
endmodule

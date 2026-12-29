// Compile with: 0_common/*.sv 2_i2c/*.sv
// Icarus: iverilog -g2012 -s tb_asep_i2c_asd -o sim 0_common/*.sv 2_i2c/*.sv 2_i2c/tb/tb_asep_i2c_asd.sv && vvp sim
`timescale 1ns/1ps
module tb_asep_i2c_asd;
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

  wire sv, sr, sl, se, hv, dn, ok, xc, xl, xt, xa, fo; wire [31:0] sd, tsq; wire [2:0] sc; wire [1:0] tsmq;
  wire pv, pr, pl; wire [31:0] pd; wire [2:0] pc; reg fol; reg [1:0] tsm; reg [31:0] tsv;
  tb_src src (clk, sv, sr, sd, sc, sl, se);
  integer nd = 0; reg [4:0] st; always @(posedge clk) if (dn) begin nd = nd + 1; st = {ok, xc, xl, xt, xa}; end
  task rh(input [6:0] s); begin fol = $urandom; tsm = $urandom; tsv = $urandom; hdr(s, fol, tsm, tsv); end endtask
  task go(input [4:0] exp);                      // send pk[], wait for done, check {ok,crc,len,type,abort}
    integer q, n0; begin
      n0 = nd; for (q = 0; q < pn; q = q + 1) src.put(pk[q]); src.fin(0);
      while (nd == n0) tick(1); #1; ck("status", st, exp);
      if (exp[4]) ck("common header", {fo, tsmq, tsq}, {fol, tsm, tsm == 0 ? 32'h0 : tsv});
    end
  endtask
  tb_sink #(.NAME("payload")) snk (clk, pv, pr, pd, pc, pl, 1'b0);
  wire [7:0] id, bm, sa; wire [1:0] mo; wire er, am, cok; wire [2:0] fm, ra; wire [4:0] ev; wire [15:0] of, len; wire [3:0] na; wire [5:0] cr;
  asep_i2c_asd dut (.clk(clk), .rst_n(rst_n), .s_valid(sv), .s_ready(sr), .s_data(sd), .s_cnt(sc), .s_last(sl), .s_err(se), .h_valid(hv), .done(dn), .ok(ok),
    .e_crc(xc), .e_len(xl), .e_type(xt), .e_abort(xa), .follow(fo), .ts_mode(tsmq), .ts(tsq), .cmd_id(id), .mode(mo), .bus_err(er), .fmt(fm), .bm_data(ev[4]), .bm_nack(ev[3]), .bm_ack(ev[2]), .bm_stop(ev[1]),
    .bm_start(ev[0]), .bm_byte(bm), .addr_mode(am), .slave_addr(sa), .offset(of), .length(len), .rsp_ack(ra), .naddr(na), .clk_rate(cr), .cfg_ok(cok), .p_valid(pv), .p_ready(pr), .p_data(pd), .p_cnt(pc), .p_last(pl));
  integer k, i; reg [7:0] v; reg [7:0] rid, rb, rs; reg [15:0] ro, rl; reg re; reg [4:0] rv; reg [3:0] rn;
  task pay(input integer c); begin for (i = 0; i < c; i = i + 1) begin v = $urandom; b(v); snk.ex(v); end if (c > 0) snk.ex_end(0); end endtask
  initial begin
    reset;
    for (k = 0; k < 270; k = k + 1) begin
      rh(7'h02); {rid, rb, rs, re, rv, rn} = {$urandom, $urandom}; ro = $urandom; rl = $urandom % 70; b(rid);
      case (k % 9)
        0: begin b({1'b1, re, 1'b0, rv}); if (rv[4]) b(rb); go(5'b10000); ck("event", {mo, ev, rv[4] ? bm : 8'h0}, {2'b10, rv, rv[4] ? rb : 8'h0}); end
        1, 2: begin b({1'b0, re, 2'b00, rv[0], (k % 9 == 1) ? 3'd0 : 3'd1}); b(rs); b2(ro); b2(rl); if (k % 9 == 1) pay(rl); crc_from(0); go(5'b10000);
             ck("bulk command", {mo, fm, am, sa, of, len}, {2'b00, (k % 9 == 1) ? 3'd0 : 3'd1, rv[0], rs, ro, rl}); end
        3: begin b({1'b0, re, 6'd2}); b2(rl); b(rs); pay((rl + 10) / 8); crc_from(0); go(5'b10000); ck("ack", {mo, fm, len, sa}, {2'b00, 3'd2, rl, rs}); end
        4: begin b({1'b0, re, 6'd3}); b2(rl); b(rs); b({rv[2:0], 5'h1F}); pay(rl); crc_from(0); go(5'b10000); ck("read rsp", {fm, len, sa, ra}, {3'd3, rl, rs, rv[2:0]}); end
        5, 8: begin b({1'b0, re, 1'b1, 3'd0, (k % 9 == 5) ? 2'd0 : 2'd3}); b(rn); b(rb & 8'h3F); pay(rn); crc_from(0); go(5'b10000); ck("cfg", {mo, na, cr}, {2'b01, rn, rb[5:0]}); end
        6: begin b({1'b0, re, 6'h21}); b(rn); crc_from(0); go(5'b10000); ck("cfg read", {mo, fm, na}, {2'b01, 3'd1, rn}); end
        7: begin b({1'b0, re, 6'h22}); b(rn); b(rv[0]); crc_from(0); go(5'b10000); ck("cfg ack", {mo, fm, cok}, {2'b01, 3'd2, rv[0]}); end
      endcase
      ck("id, bus error", {id, er}, {rid, re});
    end
    rh(7'h02); b(1); b(8'h01); b(8'hA0); b2(1); b2(2); crc_from(0); pk[mhb+4] = pk[mhb+4] ^ 4; go(5'b01000);
    rh(7'h03); b(1); b(8'h01); b(8'hA0); b2(1); b2(2); crc_from(0); go(5'b00010);
    finish_tb(snk.errors + snk.left(0));
  end
endmodule

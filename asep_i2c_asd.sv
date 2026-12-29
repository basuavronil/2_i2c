// asep_i2c_asd (7.5) : I2C decapsulator. Payload contents are listed in asep_i2c_ase.
module asep_i2c_asd (
  input  wire        clk, rst_n,
  input  wire        s_valid,
  output wire        s_ready,
  input  wire [31:0] s_data,
  input  wire [2:0]  s_cnt,
  input  wire        s_last, s_err,
  // packet status: h_valid = fields valid, done = packet closed, ok = all checks passed
  output wire        h_valid, done, ok, e_crc, e_len, e_type, e_abort,
  output wire        follow,
  output wire [1:0]  ts_mode,
  output wire [31:0] ts,
  output wire [7:0]  cmd_id,
  output wire [1:0]  mode,
  output wire        bus_err,
  output wire [2:0]  fmt,                      // bulk and configuration mode
  output wire        bm_data, bm_nack, bm_ack, bm_stop, bm_start,
  output wire [7:0]  bm_byte,
  output wire        addr_mode,
  output wire [7:0]  slave_addr,
  output wire [15:0] offset, length,
  output wire [2:0]  rsp_ack,
  output wire [3:0]  naddr,
  output wire [5:0]  clk_rate,
  output wire        cfg_ok,
  output wire        p_valid,
  input  wire        p_ready,
  output wire [31:0] p_data,
  output wire [2:0]  p_cnt,
  output wire        p_last
);
  wire [127:0] th; wire [20:0] u_pl; wire u_kn; wire [15:0] u_tl;
  asep_pkt_rx #(.STYPE(asep_pkg::ST_I2C)) u_rx (.clk(clk), .rst_n(rst_n), .s_valid(s_valid), .s_ready(s_ready),
    .s_data(s_data), .s_cnt(s_cnt), .s_last(s_last), .s_err(s_err), .hold(1'b0),
    .h_valid(h_valid), .follow(follow), .ts_mode(ts_mode), .ts(ts), .thdr(th), .plen(u_pl), .plen_known(u_kn),
    .p_valid(p_valid), .p_ready(p_ready), .p_data(p_data), .p_cnt(p_cnt), .p_last(p_last),
    .tail(u_tl), .done(done), .ok(ok), .e_crc(e_crc), .e_len(e_len), .e_type(e_type), .e_abort(e_abort));
  wire       rsp = fmt[1];                     // ack/nack and read response: length first
  assign cmd_id  = th[127:120];
  assign mode    = {th[119], th[117]};
  assign bus_err = th[118];
  assign fmt     = th[114:112];
  assign {bm_data, bm_nack, bm_ack, bm_stop, bm_start} = th[116:112];
  assign bm_byte    = th[111:104];
  assign addr_mode  = th[115];
  assign slave_addr = rsp ? th[95:88]  : th[111:104];
  assign offset     = th[103:88];
  assign length     = rsp ? th[111:96] : th[87:72];
  assign rsp_ack    = th[87:85];
  assign naddr      = th[107:104];
  assign clk_rate   = th[101:96];
  assign cfg_ok     = th[96];
endmodule

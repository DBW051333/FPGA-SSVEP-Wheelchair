`timescale 1ns/1ps
module tb_auto_round;
 reg clk=0;always #5 clk=~clk;
 reg rst=0,stop=0,start=0,inject=0,match_=0;reg [2:0] label=0;
 wire rx,tx,round_,cmd,stream,fresh,fault,cancel;wire [2:0] code,display,ui,dc,pc;
 wire [1:0] page,session;wire dv,pv;
 ssvep_live_frontend #(.CLOCK_HZ(1000),.BAUD(100),.AUTO_MODE(1),.COOLDOWN_CYCLES(1000),.RETRY_CYCLES(3000)) dut(
 .clk(clk),.rst_n(rst),.start_press(start),.stop_press(stop),.receiver_rx(rx),.receiver_tx(tx),.diagnostic_tx(),
 .ui_page(page),.ui_session_page(session),.ui_state(ui),.display_code(display),.page_restart(cancel),.round_start(round_),
 .stream_on(stream),.signal_fresh(fresh),.fault(fault),.command_valid(cmd),.command_code(code));
 startup_reply_model #(.CLOCK_HZ(1000),.BAUD(100)) receiver(clk,rst,tx,1'b1,rx);
 page_command_router router(clk,rst,round_,stop,1'b0,1'b0,cmd,code,page,session,cancel,dv,dc,pv,pc);
 integer rounds=0,commands=0,actions=0;reg was_round=0;reg [1:0] result_kind=0;
 always @(posedge clk)begin if(round_)rounds=rounds+1;if(receiver.valid)commands=commands+1;if(dv||pv)actions=actions+1;end
 task tick;begin @(negedge clk);end endtask
 task confirm(input [2:0] lab);begin
  wait(dut.trial_running);repeat(4)tick();label=lab;inject=1;match_=1;tick();inject=0;match_=0;repeat(3)tick();
 end endtask
 initial begin
  force dut.live_update=inject;force dut.live_match=match_;force dut.live_label=label;
  force dut.signal_fresh=1'b1;force dut.numeric_fault=1'b0;force dut.overrun=1'b0;
  repeat(4)tick();rst=1;wait(rounds==1);wait(commands==3);
  if(commands!=3)$fatal(1,"startup count %0d",commands);
  confirm(4);if(page!=1||actions!=0)$fatal(1,"17Hz did not page without motion");
  wait(rounds==2);if(commands!=3||session!=1)$fatal(1,"round restarted receiver or wrong page");
  confirm(0);if(actions!=1)$fatal(1,"power command missing");
  repeat(500)tick();if(rounds!=2)$fatal(1,"cooldown too short");
  wait(rounds==3);confirm(3);if(page!=2)$fatal(1,"15Hz next page");
  wait(rounds==4);confirm(3);if(page!=0)$fatal(1,"page wrap");
  wait(rounds==5);confirm(0);if(actions!=2)$fatal(1,"direction after automatic rounds");
  wait(rounds==6);wait(rounds==7);tick();
  if(display!=0||commands!=3||actions!=2)$fatal(1,"18-second no-decision round did not restart cleanly");
  stop=1;tick();stop=0;repeat(5000)tick();
  if(dut.trial_running||rounds!=7)$fatal(1,"stop auto resumed rounds=%0d trial=%b state=%0d",rounds,dut.trial_running,dut.state);
  start=1;tick();start=0;wait(rounds==8);wait(commands==7);if(commands!=7)$fatal(1,"manual fault recovery startup");
  $display("AUTO ROUND PASS: no start key, single UART initialization, cooldown, gaze pages, fresh rounds, stop latch");$finish;
 end
 initial begin #1000000;$fatal(1,"automatic round timeout rounds=%0d commands=%0d",rounds,commands);end
endmodule

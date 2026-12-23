// R02: value snapshots, not class handles. A mailbox copies each packed record.
// The generator's intended beat and the monitor's observations are independent.
typedef struct packed {
  logic [31:0] seq_id;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic        write;
  logic [1:0]  trans;
  logic [2:0]  burst;
} ahb_expected_beat_t;

typedef enum logic [1:0] {
  R02_ADDR_ACCEPT, R02_DATA_COMPLETE, R02_RESET_ABORT
} ahb_observation_kind_t;

typedef struct packed {
  ahb_observation_kind_t kind;
  logic [31:0] obs_id;
  logic [31:0] addr;
  logic [31:0] wdata;
  logic        write;
  logic [1:0]  trans;
  logic [2:0]  burst;
  logic [1:0]  resp;
} ahb_observation_t;

class ahb_trans_item;
  rand logic        Hwrite;
  rand logic [1:0]  Htrans;
  rand logic [2:0]  Hsize;
  rand logic [31:0] Haddr;
  rand logic [2:0]  Hburst;
  rand logic [31:0] Hwdata;
       logic [31:0] Hrdata;
  rand logic [7:0]  length;
  rand logic        Hresetn;
  rand bit          reset_dis;      
  rand bit          busy_cycles_dis; 
  rand int          busy_cycles;     
  rand bit          error_injection;  
  	   logic [1:0]  Hresp;     
       logic        Hreadyout;
  // Assigned by the monitor at an actual ready-edge; not randomized or driven.
  int unsigned observed_id = 0;
  
  // CONSTRAINTS
  
  constraint fixed_word_transfer { Hsize == 3'b010; }
  
  constraint valid_length {
  	length inside {[1:16]};
    ((4 * length) + Haddr[9:0]) <= 1024;
}
  
  constraint valid_haddr { Haddr[1:0] == 2'b00; }
  
  constraint c_haddr_range {
    if (~error_injection) {
      Haddr dist {
        [32'h8000_0000 : 32'h83FF_FFFF] := 33, 
        [32'h8400_0000 : 32'h87FF_FFFF] := 33, 
        [32'h8800_0000 : 32'h8BFF_FFFF] := 34 
      };
    } else {
      Haddr inside {[32'h8C00_0000 : 32'h8FFF_FFFF]}; 
    }
  }
      
  constraint hwdata_dist {
    Hwdata dist {
      [32'h0000_0000 : 32'h0000_FFFF] := 50,
      [32'h0001_0000 : 32'hFFFF_FFFF] := 50
    };
  }

  constraint busy_disable_const     {(busy_cycles_dis == 1)->(busy_cycles== 0); }
  constraint busy_cycles_limit    	{ busy_cycles <= 10; }
  constraint busy_cycles_at_nonseq  { (Htrans != 2'b11) -> (busy_cycles == 0); }
  constraint busy_dist_const   {if (busy_cycles_dis == 0) 
    								busy_cycles dist {0 := 95, [1:10] := 5}; }

  constraint reset_disable_const    {(reset_dis == 1)  -> (Hresetn == 1); }
  constraint reset_dist_const       {if(reset_dis == 0)
    								Hresetn dist {1 := 95, 0 := 5}; }
      
       function void print();
    $display("[AHB_TRANS_ITEM] Haddr=%0h  Hwdata=%0h  Hrdata=%0h  Hwrite=%0b  Htrans=%0b Hsize = %0b Hburst=%0b Hresetn=%b reset_dis=%0b busy_cycles_dis=%0b busy_cycles=%0d error_injection=%0b",
              Haddr, Hwdata, Hrdata, Hwrite, Htrans, Hsize, Hburst, Hresetn, reset_dis, busy_cycles_dis, busy_cycles, error_injection);
  endfunction

  function void copy(ahb_trans_item other);
    
    if (other == null) return;
    
    Hwrite = other.Hwrite;
    Htrans = other.Htrans;
    Hsize  = other.Hsize;
    Haddr  = other.Haddr;
    Hburst = other.Hburst;
    Hwdata = other.Hwdata;
    Hrdata = other.Hrdata;
    length = other.length;
    Hresetn = other.Hresetn;
    reset_dis = other.reset_dis;
    busy_cycles_dis = other.busy_cycles_dis;
    busy_cycles = other.busy_cycles;
	error_injection = other.error_injection;
  endfunction

endclass

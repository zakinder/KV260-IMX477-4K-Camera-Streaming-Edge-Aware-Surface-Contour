library ieee;
use ieee.std_logic_1164.all;

-- One DDR beat holds one RGB10 camera sample and its own RGB8 baseline.
-- Retain each half until its downstream AXI stream accepts it.
entity rev3_pair_split is
  port (
    aclk, aresetn : in std_logic;
    s_axis_tdata : in std_logic_vector(63 downto 0);
    s_axis_tuser, s_axis_tlast, s_axis_tvalid : in std_logic;
    s_axis_tready : out std_logic;
    camera_tdata : out std_logic_vector(31 downto 0);
    camera_tkeep, camera_tstrb : out std_logic_vector(3 downto 0);
    camera_tuser, camera_tlast, camera_tvalid : out std_logic;
    camera_tready : in std_logic;
    baseline_tdata : out std_logic_vector(23 downto 0);
    baseline_tuser, baseline_tlast, baseline_tvalid : out std_logic;
    baseline_tready : in std_logic
  );
  attribute X_INTERFACE_INFO : string;
  attribute X_INTERFACE_PARAMETER : string;
  attribute X_INTERFACE_INFO of aclk : signal is "xilinx.com:signal:clock:1.0 aclk CLK";
  attribute X_INTERFACE_PARAMETER of aclk : signal is "ASSOCIATED_BUSIF s_axis:camera:baseline, ASSOCIATED_RESET aresetn";
  attribute X_INTERFACE_INFO of aresetn : signal is "xilinx.com:signal:reset:1.0 aresetn RST";
  attribute X_INTERFACE_PARAMETER of aresetn : signal is "POLARITY ACTIVE_LOW";
  attribute X_INTERFACE_INFO of s_axis_tdata : signal is "xilinx.com:interface:axis:1.0 s_axis TDATA";
  attribute X_INTERFACE_INFO of s_axis_tuser : signal is "xilinx.com:interface:axis:1.0 s_axis TUSER";
  attribute X_INTERFACE_INFO of s_axis_tlast : signal is "xilinx.com:interface:axis:1.0 s_axis TLAST";
  attribute X_INTERFACE_INFO of s_axis_tvalid : signal is "xilinx.com:interface:axis:1.0 s_axis TVALID";
  attribute X_INTERFACE_INFO of s_axis_tready : signal is "xilinx.com:interface:axis:1.0 s_axis TREADY";
  attribute X_INTERFACE_INFO of camera_tdata : signal is "xilinx.com:interface:axis:1.0 camera TDATA";
  attribute X_INTERFACE_INFO of camera_tuser : signal is "xilinx.com:interface:axis:1.0 camera TUSER";
  attribute X_INTERFACE_INFO of camera_tlast : signal is "xilinx.com:interface:axis:1.0 camera TLAST";
  attribute X_INTERFACE_INFO of camera_tvalid : signal is "xilinx.com:interface:axis:1.0 camera TVALID";
  attribute X_INTERFACE_INFO of camera_tready : signal is "xilinx.com:interface:axis:1.0 camera TREADY";
  attribute X_INTERFACE_INFO of camera_tkeep : signal is "xilinx.com:interface:axis:1.0 camera TKEEP";
  attribute X_INTERFACE_INFO of camera_tstrb : signal is "xilinx.com:interface:axis:1.0 camera TSTRB";
  attribute X_INTERFACE_INFO of baseline_tdata : signal is "xilinx.com:interface:axis:1.0 baseline TDATA";
  attribute X_INTERFACE_INFO of baseline_tuser : signal is "xilinx.com:interface:axis:1.0 baseline TUSER";
  attribute X_INTERFACE_INFO of baseline_tlast : signal is "xilinx.com:interface:axis:1.0 baseline TLAST";
  attribute X_INTERFACE_INFO of baseline_tvalid : signal is "xilinx.com:interface:axis:1.0 baseline TVALID";
  attribute X_INTERFACE_INFO of baseline_tready : signal is "xilinx.com:interface:axis:1.0 baseline TREADY";
end entity;
architecture rtl of rev3_pair_split is
  signal payload : std_logic_vector(63 downto 0);
  signal sof, eol, camera_valid, baseline_valid, can_load : std_logic;
begin
  can_load <= (not camera_valid or camera_tready) and (not baseline_valid or baseline_tready);
  s_axis_tready <= aresetn and can_load;
  camera_tvalid <= camera_valid;
  baseline_tvalid <= baseline_valid;
  camera_tdata <= payload(31 downto 0);
  baseline_tdata <= payload(55 downto 32);
  camera_tkeep <= "1111";
  camera_tstrb <= "1111";
  camera_tuser <= sof;
  baseline_tuser <= sof;
  camera_tlast <= eol;
  baseline_tlast <= eol;
  process(aclk)
  begin
    if rising_edge(aclk) then
      if aresetn='0' then
        camera_valid <= '0';
        baseline_valid <= '0';
      elsif can_load='1' then
        camera_valid <= s_axis_tvalid;
        baseline_valid <= s_axis_tvalid;
        if s_axis_tvalid='1' then
          payload <= s_axis_tdata;
          sof <= s_axis_tuser;
          eol <= s_axis_tlast;
        end if;
      else
        if camera_tready='1' then camera_valid <= '0'; end if;
        if baseline_tready='1' then baseline_valid <= '0'; end if;
      end if;
    end if;
  end process;
end architecture;

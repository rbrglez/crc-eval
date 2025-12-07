--------------------------------------------------------------------------------
-- crc_eval
--------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library olo_dev;

library olo;
use olo.olo_base_pkg_array.all;
use olo.olo_base_pkg_math.all;
use olo.olo_base_pkg_string.all;

entity crc_eval is
    generic(
        G_DATA_WIDTH : positive := 16;
        G_CRC_NAME   : string   := "CRC-32/ISO-HDLC";
        G_BYTE_ORDER : string   := "MSB_FIRST"
    );
    port(
        i_clk  : in std_logic;
        i_rstn : in std_logic;

        i_inputs_reduce_data_develop  : in std_logic;
        i_inputs_reduce_latch_develop : in std_logic;

        o_outputs_reduce_data_develop : out std_logic;
        i_outputs_reduce_latch_develop : in  std_logic;

        i_inputs_reduce_data_stable  : in std_logic;
        i_inputs_reduce_latch_stable : in std_logic;

        o_outputs_reduce_data_stable : out std_logic;
        i_outputs_reduce_latch_stable : in  std_logic

    );
end entity crc_eval;

architecture rtl of crc_eval is

    -----------------------------------------------------------------------------------------------
    -- Types
    -----------------------------------------------------------------------------------------------
    type CrcName_t is (
            Crc8_DvbS2,
            Crc16_DectX,
            Crc32_IsoHdlc
        );

    type CrcSettings_r is record
        name          : CrcName_t;
        polynomial    : std_logic_vector;
        initialValue  : std_logic_vector;
        bitOrder      : string;
        bitFlipOutput : boolean;
        xorOutput     : std_logic_vector;
    end record;

    -----------------------------------------------------------------------------------------------
    -- Functions
    -----------------------------------------------------------------------------------------------
    -- Get crc algorithms from https://crccalc.com
    function getCrcSettings (crcName : in string) return CrcSettings_r is
    begin
        if toUpper(crcName) = "CRC-8/DVB-S2" then
            return CrcSettings_r'(
                name          => Crc8_DvbS2,
                polynomial    => x"D5",
                initialValue  => x"00",
                bitOrder      => "MSB_FIRST",
                bitFlipOutput => false,
                xorOutput     => x"00"
            );
        elsif toUpper(crcName) = "CRC-16/DECT-X" then
            return CrcSettings_r'(
                name          => Crc16_DectX,
                polynomial    => x"0589",
                initialValue  => x"0000",
                bitOrder      => "MSB_FIRST",
                bitFlipOutput => false,
                xorOutput     => x"0000"
            );
        elsif toUpper(crcName) = "CRC-32/ISO-HDLC" then
            return CrcSettings_r'(
                name          => Crc32_IsoHdlc,
                polynomial    => x"04C11DB7",
                initialValue  => x"FFFFFFFF",
                bitOrder      => "LSB_FIRST",
                bitFlipOutput => true,
                xorOutput     => x"FFFFFFFF"
            );
        else
            assert false
                report "Error: Unsupported crcName"
                severity error;
        end if;
    end function;

    ----------------------------------------------------------------------------
    -- Constants
    ----------------------------------------------------------------------------
    constant C_CRC_SETTINGS : CrcSettings_r := getCrcSettings(G_CRC_NAME);

    ----------------------------------------------------------------------------
    -- Signals
    ----------------------------------------------------------------------------
    signal rst : std_logic;
begin

    ----------------------------------------------------------------------------
    -- Evaluation Module
    ----------------------------------------------------------------------------
    B_CRC_DEVELOP : block is
        ------------------------------------------------------------------------
        -- Constants
        ------------------------------------------------------------------------
        -- out_ready + in_valid + in_last + in_first + in_be + in_data 
        constant C_INPUTS_CONCAT : positive := 1 + 1 + 1 + 1 + G_DATA_WIDTH / 8 + G_DATA_WIDTH;
        -- in_ready + out_valid + out_crc
        constant C_OUTPUTS_CONCAT : positive := 1 + 1 + C_CRC_SETTINGS.polynomial'length;

        ------------------------------------------------------------------------
        -- Signals
        ------------------------------------------------------------------------
        signal inputs_reduce_concat : std_logic_vector(C_INPUTS_CONCAT - 1 downto 0);

        signal outputs_reduce_concat : std_logic_vector(C_OUTPUTS_CONCAT - 1 downto 0);

        signal in_ready : std_logic;
        signal in_valid : std_logic;
        signal in_last  : std_logic;
        signal in_first : std_logic;
        signal in_be    : std_logic_vector(G_DATA_WIDTH / 8 - 1 downto 0);
        signal in_data  : std_logic_vector(G_DATA_WIDTH - 1 downto 0);

        signal out_ready : std_logic;
        signal out_valid : std_logic;
        signal out_crc   : std_logic_vector(C_CRC_SETTINGS.polynomial'length - 1 downto 0);
    begin

        u_inputs_reduce : entity work.in_reduce
            generic map (
                Size_g => C_INPUTS_CONCAT
            )
            port map (
                Clk      => i_clk,
                Data     => i_inputs_reduce_data_develop,
                Latch    => i_inputs_reduce_latch_develop,
                DutPorts => inputs_reduce_concat
            );

        out_ready <= inputs_reduce_concat(C_INPUTS_CONCAT - 1);
        in_valid  <= inputs_reduce_concat(C_INPUTS_CONCAT - 2);
        in_last   <= inputs_reduce_concat(C_INPUTS_CONCAT - 3);
        in_first  <= inputs_reduce_concat(C_INPUTS_CONCAT - 4);
        in_be     <= inputs_reduce_concat(G_DATA_WIDTH / 8 + G_DATA_WIDTH - 1 downto G_DATA_WIDTH);
        in_data   <= inputs_reduce_concat(G_DATA_WIDTH - 1 downto 0);

        u_crc_develop : entity olo_dev.olo_base_crc
            generic map (
                DataWidth_g     => G_DATA_WIDTH,
                Polynomial_g    => C_CRC_SETTINGS.polynomial,
                InitialValue_g  => C_CRC_SETTINGS.initialValue,
                BitOrder_g      => C_CRC_SETTINGS.bitOrder,
                ByteOrder_g     => G_BYTE_ORDER,
                BitflipOutput_g => C_CRC_SETTINGS.bitFlipOutput,
                XorOutput_g     => C_CRC_SETTINGS.xorOutput
            )
            port map (
                Clk => i_clk,
                Rst => rst,

                In_Ready => in_ready,
                In_Valid => in_valid,
                In_Last  => in_last,
                In_First => in_first,
                In_Be    => in_be,
                In_Data  => in_data,

                Out_Ready => out_ready,
                Out_Valid => out_valid,
                Out_Crc   => out_crc
            );

        outputs_reduce_concat <= in_ready & out_valid & out_crc;

        u_outputs_reduce : entity work.out_reduce
            generic map (
                Size_g => C_OUTPUTS_CONCAT
            )
            port map (
                Clk      => i_clk,
                Data     => o_outputs_reduce_data_develop,
                Latch    => i_outputs_reduce_latch_develop,
                DutPorts => outputs_reduce_concat
            );

    end block;

    B_CRC_STABLE : block is
        ------------------------------------------------------------------------
        -- Constants
        ------------------------------------------------------------------------
        -- out_ready + in_valid + in_last + in_first + in_data 
        constant C_INPUTS_CONCAT : positive := 1 + 1 + 1 + 1 + G_DATA_WIDTH;
        -- in_ready + out_valid + out_crc
        constant C_OUTPUTS_CONCAT : positive := 1 + 1 + C_CRC_SETTINGS.polynomial'length;

        ------------------------------------------------------------------------
        -- Signals
        ------------------------------------------------------------------------
        signal inputs_reduce_concat : std_logic_vector(C_INPUTS_CONCAT - 1 downto 0);

        signal outputs_reduce_concat : std_logic_vector(C_OUTPUTS_CONCAT - 1 downto 0);

        signal in_ready : std_logic;
        signal in_valid : std_logic;
        signal in_last  : std_logic;
        signal in_first : std_logic;
        signal in_data  : std_logic_vector(G_DATA_WIDTH - 1 downto 0);

        signal out_ready : std_logic;
        signal out_valid : std_logic;
        signal out_crc   : std_logic_vector(C_CRC_SETTINGS.polynomial'length - 1 downto 0);
    begin

        u_inputs_reduce : entity work.in_reduce
            generic map (
                Size_g => C_INPUTS_CONCAT
            )
            port map (
                Clk      => i_clk,
                Data     => i_inputs_reduce_data_stable,
                Latch    => i_inputs_reduce_latch_stable,
                DutPorts => inputs_reduce_concat
            );

        out_ready <= inputs_reduce_concat(C_INPUTS_CONCAT - 1);
        in_valid  <= inputs_reduce_concat(C_INPUTS_CONCAT - 2);
        in_last   <= inputs_reduce_concat(C_INPUTS_CONCAT - 3);
        in_first  <= inputs_reduce_concat(C_INPUTS_CONCAT - 4);
        in_data   <= inputs_reduce_concat(G_DATA_WIDTH - 1 downto 0);

        u_crc_stable : entity olo.olo_base_crc
            generic map (
                DataWidth_g     => G_DATA_WIDTH,
                Polynomial_g    => C_CRC_SETTINGS.polynomial,
                InitialValue_g  => C_CRC_SETTINGS.initialValue,
                BitOrder_g      => C_CRC_SETTINGS.bitOrder,
                ByteOrder_g     => G_BYTE_ORDER,
                BitflipOutput_g => C_CRC_SETTINGS.bitFlipOutput,
                XorOutput_g     => C_CRC_SETTINGS.xorOutput
            )
            port map (
                Clk => i_clk,
                Rst => rst,

                In_Ready => in_ready,
                In_Valid => in_valid,
                In_Last  => in_last,
                In_First => in_first,
                In_Data  => in_data,

                Out_Ready => out_ready,
                Out_Valid => out_valid,
                Out_Crc   => out_crc
            );

        outputs_reduce_concat <= in_ready & out_valid & out_crc;

        u_outputs_reduce : entity work.out_reduce
            generic map (
                Size_g => C_OUTPUTS_CONCAT
            )
            port map (
                Clk      => i_clk,
                Data     => o_outputs_reduce_data_stable,
                Latch    => i_outputs_reduce_latch_stable,
                DutPorts => outputs_reduce_concat
            );

    end block;

    ----------------------------------------------------------------------------
    -- Support Modules
    ----------------------------------------------------------------------------
    u_reset_gen : entity olo.olo_base_reset_gen
        generic map (
            RstInPolarity_g => '0' -- Active Low reset input
        )
        port map (
            Clk    => i_clk,
            RstOut => rst, -- Active High reset output
            RstIn  => i_rstn
        );

end architecture rtl;
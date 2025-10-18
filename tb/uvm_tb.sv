`timescale 1ns/1ps
`include "uvm_macros.svh"

package systolic_array_pkg;
    import uvm_pkg::*;
    
    // Configuration parameters - соответствуют параметрам RTL
    parameter int ARRAY_SIZE = 4;
    parameter int DATA_WIDTH = 8;
    parameter int ACC_WIDTH  = 32;
    
    // Transaction class
    class systolic_transaction extends uvm_sequence_item;
        rand bit [DATA_WIDTH-1:0] matrix_a[ARRAY_SIZE][ARRAY_SIZE];
        rand bit [DATA_WIDTH-1:0] matrix_b[ARRAY_SIZE][ARRAY_SIZE];
        bit [ACC_WIDTH-1:0]       result[ARRAY_SIZE][ARRAY_SIZE];
        bit [ACC_WIDTH-1:0]       expected_result[ARRAY_SIZE][ARRAY_SIZE];
        
        `uvm_object_utils_begin(systolic_transaction)
            `uvm_field_sarray_int(matrix_a, UVM_ALL_ON)
            `uvm_field_sarray_int(matrix_b, UVM_ALL_ON)
            `uvm_field_sarray_int(result, UVM_ALL_ON)
            `uvm_field_sarray_int(expected_result, UVM_ALL_ON)
        `uvm_object_utils_end
        
        function new(string name = "systolic_transaction");
            super.new(name);
        endfunction
        
        // Ограничения для предотвращения переполнения
        constraint reasonable_values {
            foreach(matrix_a[i,j]) {
                matrix_a[i][j] inside {[0:15]}; // Ограничиваем значения
                matrix_b[i][j] inside {[0:15]};
            }
        }
        
        // Вычисление ожидаемого результата (golden model)
        function void calculate_expected();
            longint temp_sum;
            
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    temp_sum = 0;
                    for (int k = 0; k < ARRAY_SIZE; k++) begin
                        temp_sum += matrix_a[i][k] * matrix_b[k][j];
                    end
                    expected_result[i][j] = temp_sum[ACC_WIDTH-1:0];
                end
            end
        endfunction
        
        // Вызывается после рандомизации
        function void post_randomize();
            calculate_expected();
        endfunction
        
        // Функция для вывода матрицы
        function void print_matrix(string name, bit [ACC_WIDTH-1:0] mat[ARRAY_SIZE][ARRAY_SIZE]);
            string s;
            s = $sformatf("\n%s:\n", name);
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                s = {s, "  ["};
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    s = {s, $sformatf("%4d", mat[i][j])};
                    if (j < ARRAY_SIZE-1) s = {s, ", "};
                end
                s = {s, "]\n"};
            end
            `uvm_info("MATRIX", s, UVM_MEDIUM)
        endfunction
    endclass
    
    // Sequencer
    typedef uvm_sequencer #(systolic_transaction) systolic_sequencer;
    
    // Driver class
    class systolic_driver extends uvm_driver #(systolic_transaction);
        `uvm_component_utils(systolic_driver)
        
        virtual systolic_if vif;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if (!uvm_config_db#(virtual systolic_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "Virtual interface not set for driver")
        endfunction
        
        task run_phase(uvm_phase phase);
            forever begin
                seq_item_port.get_next_item(req);
                drive_transaction(req);
                seq_item_port.item_done();
            end
        endtask
        
        task drive_transaction(systolic_transaction trans);
            // Ждем выхода из сброса
            wait(vif.rst_n == 1'b1);
            @(posedge vif.clk);
            
            `uvm_info("DRIVER", "Driving new transaction", UVM_HIGH)
            
            // Подаем входные данные
            vif.valid <= 1'b1;
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    vif.matrix_a[i][j] <= trans.matrix_a[i][j];
                    vif.matrix_b[i][j] <= trans.matrix_b[i][j];
                end
            end
            
            @(posedge vif.clk);
            vif.valid <= 1'b0;
            
            // Ожидание завершения вычислений
            // Для массива размером N требуется 3*N-2 такта + 1 такт на Done
            repeat(3*ARRAY_SIZE) @(posedge vif.clk);
            
        endtask
    endclass
    
    // Monitor class
    class systolic_monitor extends uvm_monitor;
        `uvm_component_utils(systolic_monitor)
        
        virtual systolic_if vif;
        uvm_analysis_port #(systolic_transaction) ap;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            ap = new("ap", this);
            if (!uvm_config_db#(virtual systolic_if)::get(this, "", "vif", vif))
                `uvm_fatal("NOVIF", "Virtual interface not set for monitor")
        endfunction
        
        task run_phase(uvm_phase phase);
            systolic_transaction trans;
            
            forever begin
                @(posedge vif.clk);
                
                if (vif.valid_out) begin
                    trans = systolic_transaction::type_id::create("trans");
                    
                    // Копируем результаты
                    for (int i = 0; i < ARRAY_SIZE; i++) begin
                        for (int j = 0; j < ARRAY_SIZE; j++) begin
                            trans.result[i][j] = vif.result[i][j];
                        end
                    end
                    
                    `uvm_info("MONITOR", "Captured transaction with valid output", UVM_HIGH)
                    ap.write(trans);
                end
            end
        endtask
    endclass
    
    // Scoreboard class
    class systolic_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(systolic_scoreboard)
        
        uvm_analysis_imp #(systolic_transaction, systolic_scoreboard) analysis_export;
        
        systolic_transaction expected_queue[$];
        int passed_count;
        int failed_count;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            analysis_export = new("analysis_export", this);
            passed_count = 0;
            failed_count = 0;
        endfunction
        
        // Получение транзакции от монитора
        function void write(systolic_transaction trans);
            bit match = 1;
            systolic_transaction exp_trans;
            
            if (expected_queue.size() == 0) begin
                `uvm_error("SCOREBOARD", "Received unexpected transaction")
                failed_count++;
                return;
            end
            
            exp_trans = expected_queue.pop_front();
            
            // Проверка результатов
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    if (trans.result[i][j] !== exp_trans.expected_result[i][j]) begin
                        `uvm_error("SCOREBOARD", 
                            $sformatf("Mismatch at [%0d][%0d]: Expected 0x%0h, Got 0x%0h", 
                                i, j, exp_trans.expected_result[i][j], trans.result[i][j]))
                        match = 0;
                    end
                end
            end
            
            if (match) begin
                `uvm_info("SCOREBOARD", "Matrix multiplication PASSED", UVM_MEDIUM)
                passed_count++;
            end else begin
                failed_count++;
                exp_trans.print_matrix("Expected", exp_trans.expected_result);
                trans.print_matrix("Actual", trans.result);
            end
        endfunction
        
        // Добавление ожидаемой транзакции
        function void add_expected(systolic_transaction trans);
            expected_queue.push_back(trans);
        endfunction
        
        function void report_phase(uvm_phase phase);
            `uvm_info("SCOREBOARD", 
                $sformatf("Final Results: PASSED=%0d, FAILED=%0d", passed_count, failed_count),
                UVM_LOW)
        endfunction
    endclass
    
    // Coverage Collector
    class systolic_coverage extends uvm_subscriber #(systolic_transaction);
        `uvm_component_utils(systolic_coverage)
        
        covergroup matrix_cg;
            // Покрытие для углов значений
            matrix_a_corners: coverpoint trans.matrix_a[0][0] {
                bins zero = {0};
                bins low  = {[1:63]};
                bins mid  = {[64:191]};
                bins high = {[192:254]};
                bins max  = {255};
            }
            
            matrix_b_corners: coverpoint trans.matrix_b[0][0] {
                bins zero = {0};
                bins low  = {[1:63]};
                bins mid  = {[64:191]};
                bins high = {[192:254]};
                bins max  = {255};
            }
        endgroup
        
        systolic_transaction trans;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
            matrix_cg = new();
        endfunction
        
        function void write(systolic_transaction t);
            trans = t;
            matrix_cg.sample();
        endfunction
    endclass
    
    // Agent class
    class systolic_agent extends uvm_agent;
        `uvm_component_utils(systolic_agent)
        
        systolic_driver    driver;
        systolic_monitor   monitor;
        systolic_sequencer sequencer;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            
            monitor = systolic_monitor::type_id::create("monitor", this);
            
            if (get_is_active() == UVM_ACTIVE) begin
                driver = systolic_driver::type_id::create("driver", this);
                sequencer = systolic_sequencer::type_id::create("sequencer", this);
            end
        endfunction
        
        function void connect_phase(uvm_phase phase);
            if (get_is_active() == UVM_ACTIVE) begin
                driver.seq_item_port.connect(sequencer.seq_item_export);
            end
        endfunction
    endclass
    
    // Environment class
    class systolic_env extends uvm_env;
        `uvm_component_utils(systolic_env)
        
        systolic_agent      agent;
        systolic_scoreboard scoreboard;
        systolic_coverage   coverage;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            agent = systolic_agent::type_id::create("agent", this);
            scoreboard = systolic_scoreboard::type_id::create("scoreboard", this);
            coverage = systolic_coverage::type_id::create("coverage", this);
        endfunction
        
        function void connect_phase(uvm_phase phase);
            agent.monitor.ap.connect(scoreboard.analysis_export);
            agent.monitor.ap.connect(coverage.analysis_export);
        endfunction
    endclass
    
    // Base Sequence
    class systolic_base_sequence extends uvm_sequence #(systolic_transaction);
        `uvm_object_utils(systolic_base_sequence)
        
        function new(string name = "systolic_base_sequence");
            super.new(name);
        endfunction
        
        task body();
            systolic_transaction trans;
            systolic_scoreboard sb;
            
            // Получаем ссылку на scoreboard
            if (!uvm_config_db#(systolic_scoreboard)::get(null, "", "scoreboard", sb))
                `uvm_fatal("SEQ", "Cannot get scoreboard from config_db")
            
            repeat(10) begin
                trans = systolic_transaction::type_id::create("trans");
                start_item(trans);
                assert(trans.randomize());
                finish_item(trans);
                
                // Добавляем ожидаемый результат в scoreboard
                sb.add_expected(trans);
                
                `uvm_info("SEQUENCE", "Transaction sent", UVM_HIGH)
            end
        endtask
    endclass
    
    // Directed test sequences
    class identity_matrix_sequence extends uvm_sequence #(systolic_transaction);
        `uvm_object_utils(identity_matrix_sequence)
        
        function new(string name = "identity_matrix_sequence");
            super.new(name);
        endfunction
        
        task body();
            systolic_transaction trans;
            systolic_scoreboard sb;
            
            if (!uvm_config_db#(systolic_scoreboard)::get(null, "", "scoreboard", sb))
                `uvm_fatal("SEQ", "Cannot get scoreboard from config_db")
            
            trans = systolic_transaction::type_id::create("trans");
            start_item(trans);
            
            // Единичная матрица A
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    trans.matrix_a[i][j] = (i == j) ? 8'd1 : 8'd0;
                    trans.matrix_b[i][j] = 8'd5; // Произвольное значение
                end
            end
            
            trans.calculate_expected();
            finish_item(trans);
            sb.add_expected(trans);
            
            `uvm_info("SEQUENCE", "Identity matrix test sent", UVM_MEDIUM)
        endtask
    endclass
    
    class zero_matrix_sequence extends uvm_sequence #(systolic_transaction);
        `uvm_object_utils(zero_matrix_sequence)
        
        function new(string name = "zero_matrix_sequence");
            super.new(name);
        endfunction
        
        task body();
            systolic_transaction trans;
            systolic_scoreboard sb;
            
            if (!uvm_config_db#(systolic_scoreboard)::get(null, "", "scoreboard", sb))
                `uvm_fatal("SEQ", "Cannot get scoreboard from config_db")
            
            trans = systolic_transaction::type_id::create("trans");
            start_item(trans);
            
            // Нулевая матрица
            for (int i = 0; i < ARRAY_SIZE; i++) begin
                for (int j = 0; j < ARRAY_SIZE; j++) begin
                    trans.matrix_a[i][j] = 8'd0;
                    trans.matrix_b[i][j] = 8'd0;
                end
            end
            
            trans.calculate_expected();
            finish_item(trans);
            sb.add_expected(trans);
            
            `uvm_info("SEQUENCE", "Zero matrix test sent", UVM_MEDIUM)
        endtask
    endclass
    
    // Test class
    class systolic_base_test extends uvm_test;
        `uvm_component_utils(systolic_base_test)
        
        systolic_env env;
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            env = systolic_env::type_id::create("env", this);
            
            // Передаем scoreboard в config_db для использования в sequences
            uvm_config_db#(systolic_scoreboard)::set(this, "*", "scoreboard", env.scoreboard);
        endfunction
        
        task run_phase(uvm_phase phase);
            systolic_base_sequence seq;
            
            phase.raise_objection(this);
            
            `uvm_info("TEST", "Starting systolic array test", UVM_LOW)
            
            seq = systolic_base_sequence::type_id::create("seq");
            seq.start(env.agent.sequencer);
            
            // Ожидание завершения всех транзакций
            #1000ns;
            
            phase.drop_objection(this);
        endtask
        
        function void report_phase(uvm_phase phase);
            uvm_report_server rs;
            int err_num;
            
            super.report_phase(phase);
            
            rs = uvm_report_server::get_server();
            err_num = rs.get_severity_count(UVM_ERROR);
            
            if (err_num == 0) begin
                `uvm_info("TEST", "*** TEST PASSED ***", UVM_LOW)
            end else begin
                `uvm_error("TEST", $sformatf("*** TEST FAILED with %0d errors ***", err_num))
            end
        endfunction
    endclass
    
    // Directed test with corner cases
    class systolic_directed_test extends systolic_base_test;
        `uvm_component_utils(systolic_directed_test)
        
        function new(string name, uvm_component parent);
            super.new(name, parent);
        endfunction
        
        task run_phase(uvm_phase phase);
            identity_matrix_sequence id_seq;
            zero_matrix_sequence zero_seq;
            systolic_base_sequence rand_seq;
            
            phase.raise_objection(this);
            
            `uvm_info("TEST", "Starting directed test", UVM_LOW)
            
            // Тест с единичной матрицей
            id_seq = identity_matrix_sequence::type_id::create("id_seq");
            id_seq.start(env.agent.sequencer);
            #200ns;
            
            // Тест с нулевой матрицей
            zero_seq = zero_matrix_sequence::type_id::create("zero_seq");
            zero_seq.start(env.agent.sequencer);
            #200ns;
            
            // Случайные тесты
            rand_seq = systolic_base_sequence::type_id::create("rand_seq");
            rand_seq.start(env.agent.sequencer);
            #1000ns;
            
            phase.drop_objection(this);
        endtask
    endclass
    
endpackage

// Interface - адаптирован под новый RTL
interface systolic_if(input bit clk);
    logic                                                   rst_n;
    logic                                                   valid;
    logic [systolic_array_pkg::DATA_WIDTH-1:0]              matrix_a[systolic_array_pkg::ARRAY_SIZE][systolic_array_pkg::ARRAY_SIZE];
    logic [systolic_array_pkg::DATA_WIDTH-1:0]              matrix_b[systolic_array_pkg::ARRAY_SIZE][systolic_array_pkg::ARRAY_SIZE];
    logic                                                   valid_out;
    logic [systolic_array_pkg::ACC_WIDTH-1:0]               result[systolic_array_pkg::ARRAY_SIZE][systolic_array_pkg::ARRAY_SIZE];
    
    // Clocking blocks
    clocking driver_cb @(posedge clk);
        output valid, matrix_a, matrix_b;
        input valid_out, result;
    endclocking
    
    clocking monitor_cb @(posedge clk);
        input valid, matrix_a, matrix_b, valid_out, result;
    endclocking
    
    // Modports
    modport DRIVER(clocking driver_cb, input clk, output rst_n);
    modport MONITOR(clocking monitor_cb, input clk, rst_n);
    
endinterface

// Testbench top module
module tb_systolic_top;
    import uvm_pkg::*;
    import systolic_array_pkg::*;
    
    bit clk;
    
    // Instantiate interface
    systolic_if vif(clk);
    
    // Instantiate DUT (используем обновленный модуль)
    systolic_array_top #(
        .ARRAY_SIZE(ARRAY_SIZE),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) dut (
        .i_clk(clk),
        .i_rst_n(vif.rst_n),
        .i_matrix_a(vif.matrix_a),
        .i_matrix_b(vif.matrix_b),
        .i_valid(vif.valid),
        .o_result(vif.result),
        .o_valid(vif.valid_out)
    );
    
    // Clock generation - 10ns период (100MHz)
    initial begin
        clk = 0;
        forever #5ns clk = ~clk;
    end
    
    // Reset generation
    initial begin
        vif.rst_n = 1'b0;
        vif.valid = 1'b0;
        
        // Инициализация матриц
        for (int i = 0; i < ARRAY_SIZE; i++) begin
            for (int j = 0; j < ARRAY_SIZE; j++) begin
                vif.matrix_a[i][j] = '0;
                vif.matrix_b[i][j] = '0;
            end
        end
        
        #20ns;
        vif.rst_n = 1'b1;
        `uvm_info("TB_TOP", "Reset released", UVM_MEDIUM)
    end
    
    // UVM configuration and test start
    initial begin
        // Сохраняем virtual interface в config_db
        uvm_config_db#(virtual systolic_if)::set(null, "*", "vif", vif);
        
        // Запуск теста
        run_test();
    end
    
    // Waveform dumping
    initial begin
        $dumpfile("systolic_array.vcd");
        $dumpvars(0, tb_systolic_top);
    end
    
    // Timeout watchdog
    initial begin
        #100us;
        `uvm_fatal("TIMEOUT", "Simulation timeout reached")
    end
    
endmodule
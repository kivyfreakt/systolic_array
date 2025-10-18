`timescale 1ns/1ps

module pe_tb;

    // Параметры
    parameter int N = 10;  // Кол-во тактов симуляции

    // Сигналы
    logic clk;
    logic arst;
    logic i_ready;
    logic [7:0] i_first_element;
    logic [7:0] i_second_element;
    logic [7:0] o_first_element;
    logic [7:0] o_second_element;
    logic [31:0] o_result;

    // Ожидаемый результат
    logic [31:0] expected_result;

    // Instantiate PE
    pe uut (
        .i_clk(clk),
        .i_arst(arst),
        .i_ready(i_ready),
        .i_first_element(i_first_element),
        .i_second_element(i_second_element),
        .o_first_element(o_first_element),
        .o_second_element(o_second_element),
        .o_result(o_result)
    );

    // Генерация тактового сигнала
    always #5 clk = ~clk;

    // Тестовая логика
    initial begin
        // Инициализация
        clk = 0;
        arst = 1;
        i_ready = 0;
        i_first_element = 0;
        i_second_element = 0;
        expected_result = 0;

        // Удерживаем сброс
        #10;
        arst = 0;
        i_ready = 1;

        // Симуляция
        for (int i = 0; i < N; i++) begin
            @(negedge clk);

            // Мониторинг
            if (o_result !== expected_result) begin
                $display("[ERROR] Несовпадение на такте %0d", i);
                $display("         i_ready = %0d", i_ready);
                $display("         first * second = %0d * %0d", i_first_element, i_second_element);
                $display("         Ожидалось: %0d, Получено: %0d", expected_result, o_result);
            end else begin
                $display("[OK] Такт %0d: o_result = %0d, ожидаемо = %0d", i, o_result, expected_result);
            end

            // Случайные входы
            i_first_element = $urandom_range(0, 255);
            i_second_element = $urandom_range(0, 255);
            
            // В середине симуляции — сброс
            if (i == N/2) begin
                arst = 1;
                expected_result = 0;
                $display("[INFO] Сброс на такте %0d", i);
                @(negedge clk);
                arst = 0;
            end

            // Ожидаем фронт такта, чтобы PE успел обновить выходы
            @(posedge clk);

            // Обновление эталонного значения
            if (arst)
                expected_result = 0;
            else
                expected_result += i_first_element * i_second_element;
    
        end

        $display("Тест завершён");
        $finish;
    end

    initial begin
        $dumpfile("pe_tb.vcd");
        $dumpvars(0, pe_tb);
    end

endmodule
module top #(
    parameter int unsigned N = 4
)( 
    input logic                      i_clk,
    input logic                      i_arst,
    input logic [N-1:0][N-1:0][7:0]  i_first_matrix,
    input logic [N-1:0][N-1:0][7:0]  i_second_matrix,
    input logic                      i_valid,

    output logic [N-1:0][N-1:0][31:0] o_result,
    output logic                      o_valid
);


    // Счетчик управления
    // Этот счетчик используется для определения момента установки сигнала o_valid и настройки необходимых управляющих сигналов.

    // Количество тактов, необходимых для выполнения умножения матриц
    localparam int unsigned MULT_CYCLES = 3*N-2;
    // `+1` для поддержки counter_q + 1;
    localparam int unsigned MULT_CYCLES_W = $clog2(MULT_CYCLES+1);

    logic [MULT_CYCLES_W-1:0] counter_d, counter_q;

    always_ff @(posedge i_clk, posedge i_arst)
        if (i_arst)
            counter_q <= 0;
        else
            counter_q <= counter_d;

    always_comb
        if (process_d == '1)
            counter_d = counter_q + 1'b1;
        else
            counter_d = '0;

    // Сигнал o_valid устанавливается для обозначения завершения умножения матриц
    logic valid_result_q;

    always_ff @(posedge i_clk, posedge i_arst)
        if (i_arst)
            valid_result_q <= '0;
        else if (counter_q == MULT_CYCLES_W'(MULT_CYCLES))
            valid_result_q <= '1;
        else
            valid_result_q <= '0;

    always_comb
        o_valid = valid_result_q;

    // Тактовый сигнал для систолического массива

    logic process_d, process_q;

    always_ff @(posedge i_clk, posedge i_arst)
        if (i_arst)
            process_q <= '0;
        else
            process_q <= process_d;

    always_comb
        if (i_valid)
            process_d = '1;
        else if (counter_q == MULT_CYCLES_W'(MULT_CYCLES+1))
            process_d = '0;
        else
            process_d = process_q;

    // Настройка матриц строк и столбцов

    localparam int unsigned PAD = 8*(N-1);
    localparam bit [PAD-1:0] APPEND_ZERO = PAD'(0);

    // Строки подаются на вход i_first_matrix PE в первом столбце.
    // Столбцы подаются на вход i_second_matrix PE в первой строке.
    logic [N-1:0][(2*N)-2:0][7:0] row_d, row_q;
    logic [N-1:0][(2*N)-2:0][7:0] col_d, col_q;

    logic [N-1:0][N-1:0][7:0] inverted_row;
    logic [N-1:0][N-1:0][7:0] inverted_col;

    // При установке i_valid настраиваются матрицы строк и столбцов. 
    // В противном случае выполняется сдвиг вправо на 1 элемент (8 бит)
    // для передачи следующих входных данных в систолический массив.

    // Если одновременно установлены (i_valid) и (counter_q != '0), 
    // условие i_valid должно иметь приоритет, так как синтезатор
    // интерпретирует if, else как приоритетное кодирование.

    for (genvar i = 0; i < N; i++) begin: perRowCol

        always_ff @(posedge i_clk, posedge i_arst)
        if (i_arst)
            row_q[i] <= '0;
        else
            row_q[i] <= row_d[i];

        always_comb
        if (i_valid)
            row_d[i] = {APPEND_ZERO, inverted_row[i]} << i*8;
        else if (counter_q != '0)
            row_d[i] = row_q[i] >> 8;
        else
            row_d[i] = row_q[i];

        // Инвертирование позиций элементов в каждой строке для формирования матрицы строк
        for (genvar j = 0; j < N; j++) begin: perRowElement

        always_comb
            inverted_row[i][j] = i_first_matrix[i][N-j-1];

        end: perRowElement

        always_ff @(posedge i_clk, posedge i_arst)
        if (i_arst)
            col_q[i] <= '0;
        else
            col_q[i] <= col_d[i];

        always_comb
        if (i_valid)
            col_d[i] = {APPEND_ZERO, inverted_col[i]} << i*8;
        else if (counter_q != '0)
            col_d[i] = col_q[i] >> 8;
        else
            col_d[i] = col_q[i];

        // Инвертирование позиций элементов в каждом столбце для формирования матрицы столбцов
        for (genvar j = 0; j < N; j++) begin: perColElement

        always_comb
            inverted_col[i][j] = i_second_matrix[N-j-1][i];

        end: perColElement
    end: perRowCol


    // добавление модуля систолического массива
    systolic_array #(.N(N)) u_systolic_array ( 
        .i_clk,
        .i_arst,
        .i_ready (process_q),
        .i_row (row_q),
        .i_col (col_q),
        .o_result
    );

endmodule

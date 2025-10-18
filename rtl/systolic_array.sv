// Данный модуль соединяет PE элементы для формирования систолического массива

module systolic_array #(
    parameter int unsigned N = 4
  )( 
    input logic i_clk,
    input logic i_arst,
    input logic i_ready,

    input logic [N-1:0][(2*N)-2:0][7:0] i_row,
    input logic [N-1:0][(2*N)-2:0][7:0] i_col,

    output logic [N-1:0][N-1:0][31:0] o_result
  );

  /* verilator lint_off UNUSED */
  // Переменная для передачи данных горизонтально между PE в одной строке
  // Выход o_first_element одного из PE соединен со входом i_first_element другого PE справа
  logic [N-1:0][N:0][7:0] row_interconnect;

  // Переменная для передачи данных вертикально между PE в одном столбце
  // Выход o_second_element одного из PE соединен со входом i_second_element другого PE нижу
  logic [N:0][N-1:0][7:0] col_interconnect;
  /* verilator lint_off UNUSED */

  for (genvar i = 0; i < N; i++) begin: PerDummyRowColInterconnect

    // Эти соединения используются для передачи данных из матрицы строк на входы i_first_element PE в первом столбце
    always_comb
      row_interconnect[i][0] = i_row[i][0];

    // Эти соединения используются для передачи данных из матрицы столбцов на входы i_second_element PE в первой строке
    always_comb
      col_interconnect[0][i] = i_col[i][0];

  end: PerDummyRowColInterconnect

  for (genvar i = 0; i < N; i++) begin: PerRow
    for (genvar j = 0; j < N; j++) begin: PerCol

        pe u_pe
        ( 
          .i_clk,
          .i_arst,
          .i_ready,
          .i_first_element (row_interconnect[i][j]),
          .i_second_element (col_interconnect[i][j]),

          .o_first_element (row_interconnect[i][j+1]),
          .o_second_element (col_interconnect[i+1][j]),
          .o_result (o_result[i][j])
        );
        
    end: PerCol
  end: PerRow

endmodule

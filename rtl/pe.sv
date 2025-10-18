// Данный модуль реализует Processing Element (PE)
// Он производит 8-битную операцию умножения со сложением  

module pe( 
    input logic i_clk,
    input logic i_arst,
    input logic i_ready,

    input logic [7:0] i_first_element,
    input logic [7:0] i_second_element,

    output logic [7:0] o_first_element,
    output logic [7:0] o_second_element,
    output logic [31:0] o_result
);

    // Реализация логики умножения со сложением

    logic [31:0] mult;
    logic [31:0] mac_d, mac_q;

    always_comb
        mult = i_first_element * i_second_element;

    always_ff @(posedge i_clk or posedge i_arst)
        if (i_arst)
            mac_q <= '0;
        else
            mac_q <= mac_d;

    always_comb
        mac_d = (i_ready) ? mac_q + mult : '0;

    always_comb
        o_result = mac_q;

    // Логика защелкивания входов и передачи их на выходы

    logic [7:0] first_q, second_q;

    always_ff @(posedge i_clk or posedge i_arst)
        if (i_arst)
            first_q <= '0;
        else if (i_ready)
            first_q <= i_first_element;
        else
            first_q <= first_q;

    always_ff @(posedge i_clk or posedge i_arst)
        if (i_arst)
            second_q <= '0;
        else if (i_ready)
            second_q <= i_second_element;
        else
            second_q <= second_q;

    always_comb
        o_first_element = first_q;

    always_comb
        o_second_element = second_q;

endmodule

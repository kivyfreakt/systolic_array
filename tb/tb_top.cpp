#include <cmath>
#include <cstdlib>
#include <iomanip>
#include <iostream>
#include <stdlib.h>
#include <vector>

#include "Vtop.h"
#include <verilated.h> 
#include <verilated_vcd_c.h>

#define MAX_SIM_TIME 1000 // Количество тактов проверки.
#define RESET_NEG_EDGE 5  // Число тактов для асинхронного сброса.
#define VERIF_START_TIME 7

#define N 4 // размерность матрицы
#define WIDTH 8 // размерность данных

const int maxValue = std::pow(2, WIDTH);
// количество тактов для установления valid на выходе
const int assertValidInput = (3 * N) + 3;

vluint64_t sim_time = 0;
vluint64_t posedge_cnt = 0;

uint8_t matrixA[N][N];
uint8_t matrixB[N][N];
uint32_t matrixC[N][N];

// установка arst на первом такте.
void dut_reset(Vtop *dut) {
    dut->i_arst = 0;

    if ((sim_time > 2) && (sim_time < RESET_NEG_EDGE)) {
        dut->i_arst = 1;
    }
}

// установка i_valid поAssert validInput after every 10 clk cycles (after reset).
void toggle_i_validInput(Vtop *dut) {
    dut->i_valid = 0;

    if ((posedge_cnt % assertValidInput == 0) && (sim_time >= RESET_NEG_EDGE)) {
        dut->i_valid = 1;
    }
}

void display_matrix(char matrix, Vtop *dut) {
    if (matrix == 'A') {
        std::cout << std::endl;
        std::cout << "Matrix A " << std::endl;
        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                std::cout << std::hex << static_cast<int>(matrixA[i][j]) << "\t";
            }
            std::cout << std::endl;
        }
    } else if (matrix == 'B') {
        std::cout << std::endl;
        std::cout << "Matrix B " << std::endl;
        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                std::cout << std::hex << static_cast<int>(matrixB[i][j]) << "\t";
            }
            std::cout << std::endl;
        }
    } else if (matrix == 'C') {
        std::cout << std::endl;
        std::cout << "Expected result Matrix:" << std::endl;
        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                std::cout << std::hex << static_cast<int>(matrixC[i][j]) << "\t";
            }
            std::cout << std::endl;
        }
    } else if (matrix == 'R') {
        std::cout << std::endl;
        std::cout << "Received matrix " << std::endl;
        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                std::cout << std::hex << static_cast<int>(dut->o_result[(N * i) + j])
                        << "\t";
            }
            std::cout << std::endl;
        }
    }
}


void initialize_matrices() {
    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) {
            matrixA[i][j] = rand() % maxValue;
            matrixB[i][j] = rand() % maxValue;
        }
    }
}

void drive_input_matrices(Vtop *dut) {

    int numArrays = (std::pow(N, 2) + 4 - 1) / 4;

    for (int i = 0; i < numArrays; i++) {
        dut->i_first_matrix[i] = 0;
        dut->i_second_matrix[i] = 0;
    }

    if ((posedge_cnt % assertValidInput == 0) && (sim_time >= RESET_NEG_EDGE)) {
        initialize_matrices();
        display_matrix('A', dut);
        display_matrix('B', dut);

        std::vector<uint8_t> singleArrayA;
        std::vector<uint8_t> singleArrayB;

        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                singleArrayA.push_back(matrixA[i][j]);
                singleArrayB.push_back(matrixB[i][j]);
            }
        }

        int index = 0;

        for (int i = 0; i < numArrays; i++) {
            for (int j = 0; j < 4; j++) {
                dut->i_first_matrix[i] |= (static_cast<uint32_t>(singleArrayA[index] << (8 * j)));
                dut->i_second_matrix[i] |= (static_cast<uint32_t>(singleArrayB[index] << (8 * j)));

                index++;
            }
        }
    }
}

void calculate_result() {
    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) {
            matrixC[i][j] = 0;
            for (int k = 0; k < N; ++k) {
                matrixC[i][j] += matrixA[i][k] * matrixB[k][j];
            }
        }
    }
}

void check_matrix(Vtop *dut) {
    if ((dut->o_valid == 1) && (sim_time >= VERIF_START_TIME)) {
        calculate_result();
        display_matrix('C', dut);

        bool incorrect = false;

        for (int i = 0; i < N; i++) {
            for (int j = 0; j < N; j++) {
                if (dut->o_result[(N * i) + j] != matrixC[i][j]) {
                    incorrect = true;
                }
            }
        }

        if (incorrect) {
            std::cout << std::endl;
            std::cerr << "ERROR: output matrix received is incorrect." << std::endl;
            display_matrix('R', dut);
            std::cout << " simtime: " << (int)sim_time << std::endl;
            std::cout << "*******************************************" << std::endl;
            exit(EXIT_FAILURE);
        } else {
            std::cout << std::endl;
            std::cout << "correct" << std::endl;
        }
    }
}

int main(int argc, char **argv, char **env) {
    srand(time(NULL));
    Verilated::commandArgs(argc, argv);
    Vtop *dut = new Vtop; // Instantiate DUT..

    Verilated::traceEverOn(true);
    VerilatedVcdC *m_trace = new VerilatedVcdC;
    dut->trace(m_trace, 5);
    m_trace->open("waveform.vcd");

    while (sim_time < MAX_SIM_TIME) {
        dut_reset(dut);

        dut->i_clk ^= 1;

        dut->eval();
        if (dut->i_clk == 1) {
            posedge_cnt++;

            toggle_i_validInput(dut);
            drive_input_matrices(dut);
            check_matrix(dut);
        }

        m_trace->dump(sim_time);

        sim_time++;
    }

    m_trace->close();
    delete dut;
    exit(EXIT_SUCCESS);
}




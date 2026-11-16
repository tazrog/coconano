# src/mem/sdram.v

`src/mem/sdram.v` is nand2mario's SDRAM controller for the Tang Nano 20K's
in-package SDRAM, from <https://github.com/nand2mario/sdram-tang-nano-20k>,
used unchanged (by way of the CoCo 3 core, where it was first run on this
board).  It is licensed under the **Apache License, Version 2.0**:
<https://www.apache.org/licenses/LICENSE-2.0>.  The author's header comment is
kept in the file.

The rest of this project is GPL v3 (see `LICENSE`); Apache 2.0 code may be
combined into a GPL v3 work.  `src/mem/xmem.v` and `src/mem/sdram_clk.v` are
this project's own.

# Packaging verification

- 153 original files verified byte-for-byte against the supplied source archive (SHA-256 manifest).
- 30 active VHDL files, 5 active XDCs and 7 original XCI configurations.
- 75 distinct testbench revisions; static work-library references and test top names resolve with no duplicate declarations within each selected file list. 16 historical pairings require review.
- Estimated language sizes: VHDL 1,322,478 bytes (98.10%); Tcl/XDC 25,564 bytes (1.90%). Generated catalog and IP configuration excluded. GitHub Linguist may differ.
- No Vivado executable was available; HDL elaboration, simulation, implementation and hardware measurements have not been rerun.

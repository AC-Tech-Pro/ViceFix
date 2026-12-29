// Headless Ghidra C Decompiler Script for ViceFix (`GhidraDecompile.java`)
// Usage (via analyzeHeadless): -postScript GhidraDecompile.java <hex_rva> <out_txt_path>
// Creates/disassembles the function at `imageBase + rva` if needed and writes
// clean C pseudo-code directly to `out_txt_path`.

import ghidra.app.decompiler.DecompInterface;
import ghidra.app.decompiler.DecompileResults;
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import java.io.FileWriter;
import java.io.PrintWriter;

public class GhidraDecompile extends GhidraScript {
    @Override
    protected void run() throws Exception {
        String[] args = getScriptArgs();
        if (args.length < 2) {
            printerr("Usage: GhidraDecompile.java <hex_rva> <out_file>");
            return;
        }
        String rawRva = args[0].trim();
        if (rawRva.startsWith("0x") || rawRva.startsWith("0X")) {
            rawRva = rawRva.substring(2);
        }
        long rva = Long.parseUnsignedLong(rawRva, 16);
        String outPath = args[1];

        Address addr = currentProgram.getImageBase().add(rva);
        Function fn = getFunctionContaining(addr);
        if (fn == null) {
            disassemble(addr);
            fn = createFunction(addr, String.format("vf_rva_%08X", rva));
        }

        StringBuilder sb = new StringBuilder();
        if (fn == null) {
            sb.append("// ERROR: Could not resolve or create function at ").append(addr).append("\n");
        } else {
            sb.append("// Function: ").append(fn.getName())
              .append(" @ ").append(fn.getEntryPoint())
              .append(" (RVA 0x").append(Long.toHexString(rva).toUpperCase()).append(")\n");
            DecompInterface ifc = new DecompInterface();
            try {
                ifc.openProgram(currentProgram);
                DecompileResults res = ifc.decompileFunction(fn, 60, monitor);
                if (res != null && res.decompileCompleted() && res.getDecompiledFunction() != null) {
                    sb.append(res.getDecompiledFunction().getC());
                } else {
                    sb.append("// ERROR: Decompilation failed: ")
                      .append(res != null ? res.getErrorMessage() : "null result").append("\n");
                }
            } finally {
                ifc.dispose();
            }
        }

        try (PrintWriter pw = new PrintWriter(new FileWriter(outPath, false))) {
            pw.print(sb.toString());
        }
    }
}

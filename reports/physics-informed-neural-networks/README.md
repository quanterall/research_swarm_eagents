# Physics in the Loss or in the Structure

**Physics-Informed, Hamiltonian and Port-Hamiltonian Neural Networks Compared.** Preprint, 30 December 2026, 24 pages.

**[Read the paper (PDF)](paper.pdf)** · [as text](report.md) · [LaTeX source](paper.tex) · [the Lean 4 proofs](checks.lean)

Physical knowledge can enter a neural network as a penalty in the training loss (physics-informed neural networks, PINNs) or in the
structure of the model (Hamiltonian and port-Hamiltonian networks). The study compares 61 papers from 2017 to 2026 and asks what each
way guarantees, how it compares with the strongest alternative, where it fails, and what a small team can build now.

- A penalty is flexible but gives no guarantee. For ordinary forward problems the papers that measured it find PINNs slower than classical
  solvers; they are more useful for inverse problems, sparse data and repeated queries.
- Structure gives properties that hold for any weights, but only for the continuous model, only if the assumed structure is right, and
  only if the time integrator respects it.
- Port-Hamiltonian networks are the most promising direction for control, but nearly all their evidence is simulated.

## How it was made, and how far to trust it

Research Swarm found 7,536 papers and read 60 of them in full, with the language model Qwen3-Coder-Next. Its first text had errors and left 26 of
the 60 papers undiscussed. An AI assistant (Claude) then checked it against the papers, rewrote large parts, and added the original
Hamiltonian network paper by hand. **No human specialist has reviewed it.** Sections 2 and 9 of the paper say more.

The table of all records found (`records.csv`), which the text mentions, is not included here, as it holds other authors' abstracts.

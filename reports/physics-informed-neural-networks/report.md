# Physics in the Loss or in the Structure: Physics-Informed, Hamiltonian and Port-Hamiltonian Neural Networks Compared

eAgent research swarm · 2026-12-30  
*Preprint, written by software from the published literature, then checked against the papers and in large part rewritten by an AI assistant (Claude); not reviewed by a human specialist*

## Abstract

Physical knowledge can enter a neural network in two ways: as a penalty in the training loss, as in physics-informed neural networks (PINNs), or in the structure of the model, as in Hamiltonian and port-Hamiltonian networks. This study compares 61 papers from 2017 to 2026, 60 read in full by software and the original Hamiltonian network paper added by hand. A penalty is flexible but gives no guarantee: the equation holds only as well as the training succeeds, and training is the main weakness. For ordinary forward problems the papers that measured it find PINNs slower than classical solvers, in one case 6,380 s against 92 s; they are more useful for inverse problems, sparse data and repeated queries. Structure gives properties that hold for any weights, such as conservation, passivity or stability, but only for the continuous model, only if the assumed structure is right, and only if the time integrator respects it. Port-Hamiltonian networks add friction, inputs and connections between parts, which plain Hamiltonian networks cannot represent. They are the most promising direction for control, but nearly all their evidence is simulated, and on a real water-tank benchmark one paper finds a grey-box and a black-box model better than its own. A small team can begin now with stable port-Hamiltonian models of single machines and with PINNs for estimating unknown parameters, each held against a classical baseline.

**Keywords:** physics-informed neural networks, Hamiltonian neural networks, port-Hamiltonian systems, passivity, structure-preserving learning, system identification, scientific machine learning

## 1. Introduction

A neural network that models a physical system can fit its data and still break the laws of physics: energy appears from nowhere, or a simulation drifts away after a few seconds. Two families of methods try to prevent this, and this study compares them.

*Physics in the loss.* A physics-informed neural network (PINN) represents the solution of a differential equation. Its training loss contains the equation's residual, that is, how badly the network violates the equation at chosen points, beside the errors on data and on boundary conditions. The equation is known; the solution, and sometimes a few coefficients, are sought.

*Physics in the structure.* A Hamiltonian neural network learns one scalar function, the energy H, and derives the motion from it. The motion then conserves the learned H by construction. The equations are not known beforehand; they are learned from observed motion. A port-Hamiltonian network is the wider case. It writes the motion as dx/dt = (J − R)∇H + Gu, where J moves energy around inside the system, R ≥ 0 removes it (friction, resistance), and G lets it in and out through ports (a motor torque, a voltage). With R = 0 and no input it is a Hamiltonian system again.

The two families are often named together, but they usually answer different questions: a PINN solves a known equation, a Hamiltonian network finds an unknown one. The study asks what each guarantees and what is only observed, how each compares with the strongest alternative, where each fails, and what a small team can build now. *Passive* means here that a system cannot give out more energy than was stored in it or put into it.

## 2. How the literature was found and chosen

The search found 7536 papers published since 2017-01-01; 3315 of them were judged to be on the topic, 3957 more have its words but were not judged, and 60 were read in full. The indexes asked were arxiv, openalex, crossref, with the queries "Hamiltonian neural network", "port-Hamiltonian neural network", "port-Hamiltonian AND machine learning", "port-Hamiltonian AND neural ODE", "dissipative Hamiltonian AND neural network", "symplectic neural network", "Lagrangian neural network", "structure-preserving AND neural network", "energy-based control AND neural network", "physics-informed neural networks", "physics-informed AND training failure", "physics-informed AND loss balancing", "physics-informed AND domain decomposition", "physics-informed AND inverse problem", "physics-informed neural operator", "physics-informed AND error analysis", "physics-informed AND uncertainty quantification", "physics-informed AND control", "physics-informed AND system identification", "physics-informed AND benchmark". Papers found in several indexes were joined by DOI, arXiv number or title. Each was graded from its title and abstract by how well it answers the request: 3, exactly what is asked for; 2, about it, but only in part or more generally; 1, touches it; 0, not about it (in the records 100, 67, 33 and 0). What got 0 was left out. Of the rest the 60 best with an openly readable full text were to be read; the others enter with their abstracts. Those read in full are dated from 2017-10-31 to 2026-09-12.

**From the papers found to the papers cited.**

| Step | Papers |
|---|---|
| Found, each counted once | 7536 |
| of these, graded by the model | 3579 |
| of these, not graded, matched by the words of the request only | 3957 |
| Left out as off the topic (grade 0) | 264 |
| Kept | 7272 |
| of these, read in full and cited | 60 |
| of these, cited from the abstract only | 0 |
| Added by hand, see below | 1 |
| Cited in this study | 61 |

Of 60 papers the full text was fetched, read, and notes were kept that its words bear out. 110 other attempts gave nothing, and the next best paper was taken: http 503 (4); put off and asked again (12); the file is too large (1); the language model gave no usable notes (30); the page has only an abstract (5); the site does not allow automated reading (15); the site refused or has no such page (6); the text did not bear out the notes taken on it (37).

18 papers carry a date after today: the index gives the date of a coming issue. They are not in the figure below.

**What was changed by hand.** The paper that introduced Hamiltonian neural networks [61] was found by the search but not read, because the language model's server refused the text. It was added by hand and read in full by an AI assistant (Claude); it is not in the table of steps above. The first text of this report, written by the language model, contained errors and did not discuss 26 of the 60 papers. The title, abstract, introduction, analysis, recommendations and conclusion were therefore rewritten by the same assistant against the texts of the papers.

**Papers on the topic by month of publication (the latest months found).**

|  | papers |
|---|---|
| 2025-11 | 151 |
| 2025-12 | 144 |
| 2026-01 | 257 |
| 2026-02 | 174 |
| 2026-03 | 235 |
| 2026-04 | 215 |
| 2026-05 | 239 |
| 2026-06 | 247 |
| 2026-07 | 250 |
| 2026-08 | 233 |
| 2026-09 | 299 |
| 2026-10 | 277 |
| 2026-11 | 270 |
| 2026-12 | 241 |

## 3. Analysis

### Physics in the loss: what PINNs can and cannot do

**What they are good at.** The original work solved the Burgers equation to a relative error of 6.7e-4 from 100 initial and boundary points and 10,000 points at which only the equation is checked [11]. The strength of the idea is that known physics, unknown coefficients and scattered data go into one training problem. Examples with real measurements are blood pressure from MRI flow data [53]; cuffless blood pressure in 15 people with about 15 times less training data than usual networks [13]; the state of health of battery cells, where data and physics together give an error of 1.32% against 3.48% for data alone and 3.94% for physics alone [6]; and lake temperature, where a simple physical rule in the loss lowers the error from 1.18 to 0.73 °C and removes physically impossible profiles [32]. A PINN joined with symbolic regression, a search for a short formula, proposed different reaction laws for two groups of subjects in Alzheimer's data [39].

**Training is the weak point.** A PINN often fails on problems that are only moderately harder, and the cause is mostly not that the network is too small. Krishnapriyan et al. [4] show that the penalty makes the loss hard to minimise; raising the difficulty step by step, or solving one time segment after another, lowers the error by up to one to two orders of magnitude. Wang et al. [1] trace failures to gradients of very different size for the equation and the boundary, and correct them with adaptive weights and another architecture; together these are 50 to 100 times more accurate, but training took 1,040 s instead of 200 s. The theory agrees: De Ryck and Mishra [3] name the training error as the key bottleneck, and show that a small residual implies a small error only when the equation itself is stable. For solutions with shocks the plain residual can even pick the wrong solution; a weak form with an entropy condition is needed, and reduces the error from about 24% to about 5.7% in one case [10].

**Many repairs, each with its conditions.** Weights that are learned for each point lower the error on a wave equation from 0.4513 to 0.0295, but only together with random re-sampling of the points; without it the same method did worse than the plain PINN, 0.8105 against 0.3792 [59]. Other repairs are constrained optimisation in place of fixed weights [40], several objectives kept apart [48], evolutionary search [27], learned loss functions, with gains from about 20% to 17% error on tasks unlike those trained on [26], and trainable activation functions [60]. Splitting time into pieces rescued a 12-day simulation on the sphere that a single network could not do [25]. Fitting the data first and adding physics later cut an inverse problem from 26.83 to 4.26 minutes, at slightly lower accuracy [52]. General software exists that brings several of these strategies together [31].

**A better form of the solution helps more than a better loss.** When the network supplies the coefficients of wavelets, derivatives are known in advance and automatic differentiation is not needed: W-PINN trained in 4.5 minutes against 66.75 for the self-adaptive PINN on one heat problem, with an error of 2.56e-4 against 1.76e-3; the nearest rival needed 11.02 minutes for 5.01e-4 [2]. For plane elasticity, networks of holomorphic functions satisfy the equations exactly, so that only the boundary has to be learned: 73 s against 724 s for the larger PINN, with stress errors 13 to 21% lower [57]. Minimising the energy of a structure in place of its equation agrees well with finite-element references [7], and small sparse networks with interpretable parts trained faster than a PINN, 216 against 1,047 s, on an oscillating problem [45].

**Kolmogorov-Arnold networks** learn functions on the connections in place of fixed activations. They are often more accurate for their size, but the plain form is slow: per training step 6 ms against 2 ms on diffusion and 74 against 16 ms on forced vibration, for errors 4 to 7 times lower on diffusion and 40 times lower on Helmholtz [51]. Three papers attack the cost: separating the variables, 8 to 287 times faster than the plain form [17]; a new implementation, up to 84 times faster than the first one [29]; and cheaper basis functions, 27.9 against 109 s [58]. On a power-grid model such a network needed 0.024 s for a trajectory where a standard solver needed 0.017 s [12]. Quantum layers were only simulated, were 15 to 40 times slower per step in most tests, and lost to a plain PINN on cavity flow [34].

### Against classical solvers

This comparison decides whether a PINN is worth using, and few of the papers make it. Those that do are sobering for a single forward problem:

| Paper | Problem | Network | Classical method |
|---|---|---|---|
| [8] | Poisson equation, 128 × 128 grid, same laptop | PINN, 6,380 s of training, low accuracy | conjugate gradients, 92.28 s, to machine precision |
| [45] | cavity flow, processor, similar accuracy | SPINN, 825 s | particle method, 517 s |
| [12] | power grid, one trajectory | 0.024 s, after training | ode45, 0.017 s |
| [14] | optical fibre, multiplications counted | PINN, 14.6% of the classical count, training left out | split-step Fourier method |
| [28] | vehicle control, simulated | 35.2 s, after training | Runge-Kutta in the same controller, 101.6 s |
| [9] | aerofoil analysis, laptop | NeuralFoil, 8 times faster, after training | XFoil, which also made the training data |

One paper says plainly that PINNs "may be many orders of magnitude slower than standard numerical methods today" [18]. The authors of a PINN that reproduces turbulent flows in three dimensions, a notable result, say that it needs more computing than conventional solvers and does not yet reach the accuracy of the best of them [23]. In high-advection transport a PINN did avoid the numerical oscillations of grid methods [15].

The way out is to use a network where its cost is paid once. Neural operators learn the map from a problem to its solution and then answer in milliseconds. Physics in the loss lets them learn with fewer solved examples: on one reaction-diffusion task the error fell from 0.1229 to 0.02563 [16]; in electromagnetic imaging the image similarity rose from 0.8522 to 0.9166 [50]. The most convincing use keeps the classical solver: a neural operator supplies the first guess, and the solver then takes 0.47 s instead of 2.44 s and still iterates to its own accuracy [42]. The hybrid of a PINN with classical iterations in [8] follows the same idea and is about as fast as the classical solver alone.

### The special case: Hamiltonian networks

**The idea and its first results.** Greydanus et al. [61] train a network to output H(q, p), positions and momenta, and take the motion from its derivatives. On unseen data the drift in energy was much lower than for an ordinary network: 0.38 against 170 on a mass and spring, 14 against 390 on a real pendulum, both in thousandths. Two facts are often left out when this is cited. The error of the prediction itself was about equal on three of the five tasks and worse on the real pendulum, 6.0 against 2.2; what improves is behaviour over long times. And what is conserved is the learned energy, which is close to the true one but not equal to it. The authors also state that the model cannot account for friction.

**Coordinates.** A Hamiltonian network needs momenta, which are often not measured. A Lagrangian network works with positions and velocities: on a double pendulum its energy error was 0.4% against 8% for an ordinary network, and it succeeded on a case with unusual coordinates where the Hamiltonian network failed [22]. The price is the inverse of a matrix in every step. Deep Lagrangian networks use the known form of a robot's equations and were tested on a real seven-joint arm: they extrapolated to faster motions better than an ordinary network and an analytic model, although the ordinary network was better on the motions it was trained on [46].

**The integrator matters as much as the network.** If the training compares the data with a simple forward Euler step, the loss cannot fall below a floor that grows with the square of the step, and the network learns a wrong energy. Symplectic integrators, which respect the geometry of such motion, remove the floor; the tests used data without noise [35]. In a model of tanks and pipes, training through Euler steps on few, noisy data gave friction coefficients 45.70 times the true ones; with a symmetric fourth-order scheme they were 1.24 times the true ones [36]. For known invariants there is a further way: a projection added to a PINN holds them to machine precision, where the usual PINN drifts [18].

**One name, different things.** Not everything called Hamiltonian learns physics. In [20] the equations of motion are known and are solved by a network with Hamilton's equations in its loss; this is a PINN, and energy is conserved only up to the training error. In [19] and [55] the Hamiltonian form is used inside ordinary classification and graph networks, because it keeps gradients from vanishing. That is a useful property, but it says nothing about mechanics; and the gain of [55] over the best other method on one benchmark, 0.2465 against 0.2485, is within the spread of the runs.

### The wider case: port-Hamiltonian networks

**What is added.** Real machines lose energy and are driven from outside. Port-Hamiltonian networks learn the energy, the loss and the input separately. This makes the learned parts readable: an outside force can be learned apart from the system and removed afterwards [36], and on a driven chaotic oscillator the model followed the true dynamics better than the baseline, 1.61 against 4.05 [21].

**What is really guaranteed.** The words "guaranteed stable" cover quite different statements:

| Paper | What is proved | On what conditions |
|---|---|---|
| [47] | global stability of the learned model | one equilibrium only; asymptotic stability needs losses in every direction |
| [5] | the controller has a bounded gain for any weights, so training needs no constraint | a suitable time-stepping scheme; it is lost with forward Euler |
| [24] | every model drawn from the learned distribution is passive, almost surely | the form of J, R and G is known, only parameters are learned |
| [54] | passivity on average for systems with noise | weak form, in expectation; approximation on bounded regions and finite times |
| [30] | flow without sources in a turbulence model, to about 1e-5 against 1e-2 | built in through the form of the output; not a Hamiltonian model |

A guarantee of stability is not a guarantee of accuracy: a stable model can be stably wrong.

**How good the predictions are.** The stable network of Roth et al. [47] learned a simulated food-heating process with an error of 1.170 K, where the strongest other model had 1.572 and an unconstrained port-Hamiltonian network 28.233. With more noise the lead shrinks: 2.595 against 2.828 at 15%. The output-error model of Moradi et al. [56], designed for noisy measurements, did very well on a simulated system. On a real benchmark, two connected water tanks, its error was 0.28, behind a grey-box model with 0.19 and a general black-box model with 0.22. Kolmogorov-Arnold networks in this form learned faster with size than usual networks on a simulated motor [37].

**Where the gain comes from is not settled.** Two careful studies temper the claims. Eidnes et al. [36] found that on a driven spring the improvement over a basic network came mostly from separating the part that depends on the state from the part that depends on time, and not from the Hamiltonian structure. Linares et al. [33] compared several formulations with several integrators on three oscillators: an energy-preserving integrator was better than a usual one on the nonlinear systems, on the linear one only with little data; which formulation is best depended on the system; on one of them an unstructured model beat one of the structured ones; and extra terms to make the equations less stiff did not help.

**Control and connection.** For engineering this is the strongest argument. Connecting passive systems gives a passive system, so parts can be learned separately and joined; [24] proves this for its models. In [5] neural controllers for six robots and for a small electric grid of six units were trained in about 10 minutes and 1.5 hours and stay stable by construction, in simulation. In [49] the dynamics of a drone were learned on the proper space of positions and rotations and then controlled, also in simulation. [44] shows a middle way: known parts of the equations, such as a mass matrix, are put in and only the rest is learned, which lowered the loss about 100 times; its code is public.

### Applications outside this comparison

Several papers show the range of PINNs without a strong rival beside them: nonlinear waves in optics and integrable equations [41, 43], and state estimation that joins a PINN with a Kalman filter [38]. They show that the method works on their problem, not that it is the best choice there.

## 4. The studies side by side

The papers read in full, from the notes taken on each. A finding is in the table only when words quoted from the paper support it.

**Approach, test and first finding of each paper read in full.**

| Paper | Approach | Tested on | Finding |
|---|---|---|---|
| Understanding and Mitigating Gradient Flow Pathologies in ... [1] | The paper analyzes gradient pathologies in PINNs by studying the gradient flow dynamics governed by the composite loss (PDE residual + data-fit terms). It identifies stiffness in the Hessian eigenvalues (especially from the ... | The paper tests on four benchmarks: 2D Helmholtz equation, 1D time-dependent Klein–Gordon equation, and 2D lid-driven cavity flow (Navier–Stokes) using both ... | Standard PINNs (M1) fail to fit boundary/initial conditions due to vanishing gradients in data-fit terms relative to residual terms, causing large prediction errors (e.g., 15.7% L2 error on Helmholtz, 17.9% on Klein–Gordon). |
| An efficient wavelet-based physics-informed neural network for ... [2] | The W-PINN reformulates physics-informed learning by representing the solution as a linear combination of wavelet basis functions, where the neural network predicts the wavelet coefficients instead of pointwise solution values. ... | The method is tested on five benchmark problems: singularly perturbed linear and nonlinear ODEs (Friedrich’s boundary layer, Example 3.1; highly singularly perturbed ... | W-PINN achieves significantly lower L2 errors than all baselines on highly singularly perturbed problems (e.g., ε=2⁻¹⁰), with Gaussian wavelet achieving 3.1e-03 error vs PINN’s 0.84 (Example 3.1, Table 3). |
| Numerical analysis of physics-informed neural networks and related ... [3] | The paper presents a unified framework for analyzing PINNs and related physics-informed models by decomposing the total approximation error into four components: approximation error (how well the model class can represent the ... | The paper does not present new experimental data or benchmarks; instead, it provides theoretical analysis and references existing numerical results (e.g., from De Ryck ... | The paper proves that for many PDEs (e.g., semilinear heat, Navier–Stokes, scalar conservation laws, Poisson), a small physics-informed loss implies a small total error (stability), provided the PDE has a well-posed inverse or satisfies ... |
| Characterizing possible failure modes in physics-informed neural ... [4] | The paper analyzes vanilla PINNs that use soft regularization via PDE-based differential operators in the loss (Eq. 3), trains a 4-layer fully-connected NN with 50 neurons per layer and tanh activations using L-BFGS, and tests ... | The paper tests on canonical 1D PDEs: convection (∂u/∂t + α ∂u/∂x = 0), reaction (∂u/∂t = ζ u(1−u)), and reaction-diffusion (∂u/∂t − χ ∂²u/∂x² − ζ u(1−u) = 0), with ... | Adding the PDE soft regularization term makes the loss landscape increasingly complex and non-smooth, especially for larger coefficients, as visualized in Fig. 3 where the z-axis scale grows by orders of magnitude. |
| Neural Port-Hamiltonian Models for Nonlinear Distributed Control: An ... [5] | Distributed controllers in port-Hamiltonian form, written so that their gain is bounded for any value of the weights; trained by back-propagation through time. | The paper tests on two benchmarks: (i) consensus of N=6 non-holonomic wheeled robots with collision avoidance (Section VI-A), and (ii) weighted power sharing and ... | The controller is output-strictly passive and has a finite gain for any weights, if one constant is chosen as the theorem says (Theorem 3). |
| Hybrid Modeling of Lithium-Ion Battery: Physics-Informed Neural ... [6] | The paper implements a Physics-Informed Neural Network (PINN) that embeds Fick's second law of diffusion (a PDE) into the loss function of a feedforward neural network. The PINN approximates the solid-phase Li-ion concentration ... | Three prismatic Li-ion cells (LP2714897-51Ah-BEV, NMC-622/graphite) cycled at 5°C, 25°C, and 45°C, with capacity check-up cycles used as training data; testing used ... | PINN achieves very low SOC estimation RMSE (0.014%–0.2%) and SOH RMSE (1.176%–2.381%) across three cells, even with limited training data. |
| An Energy Approach to the Solution of Partial Differential Equations ... [7] | The method uses Deep Neural Networks to approximate the solution fields (e.g., displacement, phase field, electric potential) and minimizes the total potential energy of the system—computed as an integral of the energy density ... | The method is tested on 1D and 2D/3D linear elasticity problems (pressurized thick cylinder, plate with hole, hollow sphere, cube with spherical hole), 1D wave equation ... | The Deep Energy Method (DEM) achieves low relative L2 errors for displacement and strain energy in linear elasticity problems, e.g., 0.5% and 3.7% for the pressurized thick cylinder, and 1.05% and 4.44% for the hollow sphere. |
| The Old and the New: Can Physics-Informed Deep-Learning Replace ... [8] | The paper evaluates PINNs as linear solvers for the Poisson equation, using a surrogate network (feedforward, fully-connected) and a residual network that computes the PDE residual via automatic differentiation. Training ... | Tests are performed on the 2D Poisson equation on a unit square with smooth (Equation 7) and non-smooth (Equation 8, 9) source terms, using collocation points from ... | PINNs converge quickly to low-frequency solution components (F-principle), but high-frequency components require many epochs and remain inaccurate without long training. |
| NeuralFoil: An Airfoil Aerodynamics Analysis Tool Using ... [9] | The model is explicit (no iterative solvers), fully differentiable, and fused with analytical post-stall models for robust extrapolation. | Validated against XFoil on out-of-distribution airfoils (e.g., Dawn One, RAE2822), with a test set of 395,665 cases; baselines include XFoil 6.98, XFoil 7.02, MSES, and ... | NeuralFoil achieves mean drag relative error of 0.37% on easy cases and 2.0% on a broad test set including post-stall and transitional flows, with speedups of 8x to 1,000x over XFoil after controlling for accuracy. |
| wPINNs: Weak Physics Informed Neural Networks for Approximating ... [10] | The paper proposes weak PINNs (wPINNs), a variant of PINNs that replaces the pointwise PDE residual with a weak entropy residual based on Kruzkhov entropies. The method uses a min-max optimization: the neural network (trial ... | The method is tested on the inviscid Burgers’ equation (scalar conservation law with f(u)=u²/2) in 1D, with four benchmark problems: standing shock, moving shock, ... | Without entropy conditions, a naive weak PINN fails to select the correct entropy solution (e.g., approximates non-entropic shocks instead of rarefactions). |
| Physics Informed Deep Learning (Part I): Data-driven Solutions of ... [11] | The method uses a deep neural network to approximate the solution u(t,x) of a PDE, then constructs a second network f(t,x) = u_t + N[u] (the PDE residual) via automatic differentiation. The total loss is MSE = MSE_u + MSE_f, ... | The paper tests on Burgers’ equation (viscosity 0.01/π), the nonlinear Schrödinger equation (complex-valued, periodic BCs), and the Allen–Cahn equation, using synthetic ... | PINNs achieve relative L2 errors of 6.7e-4 on Burgers’ equation with only 100 initial/boundary points and 10,000 collocation points, outperforming Gaussian-process-based PINNs by two orders of magnitude. |
| Physics-Informed Kolmogorov-Arnold Networks for Power System Dynamics [12] | The paper proposes PIKANs, which replace the MLP in a PINN with a Kolmogorov-Arnold Network (KAN) that uses learnable B-spline activation functions on edges instead of fixed activations at nodes. The KAN architecture is ... | The paper tests on a single-machine infinite bus (SMIB) system and a 4-bus 2-generator system, using time-domain simulation data (SciPy, 0.1 s step) with 100 and 19 ... | PIKANs achieve significantly lower median relative prediction errors for voltage angle (e_θ) than PINNs: 0.633% (PIKAN-II) vs. 0.800% (PINN-II) on SMIB, and 0.538% (PIKAN-II) vs. 2.59% (PINN-II) on 4-bus system. |
| Physics-informed neural networks for modeling physiological time ... [13] | The authors propose a PINN framework where a conventional deep neural network (CNN) is trained with a modified loss function that includes a physics-based loss derived from Taylor’s approximation of the input-output relationship. ... | The model is tested on three bioimpedance–blood pressure datasets (graphene-HGCPT, calfree-HGCPT, ring-CPT) from 15 participants, with wide BP ranges (SBP: 104–205 mmHg, ... | PINNs achieve high accuracy (ME±SDE: SBP 1.3±7.6 mmHg, DBP 0.6±6.4 mmHg, PP 2.2±6.1 mmHg) and high correlation (r=0.90, 0.89, 0.89) with only ~10% labeled data, outperforming conventional CNNs by 32–69% in correlation and 15× less labeled ... |
| Physics‐Informed Neural Network for Nonlinear Dynamics in Fiber Optics [14] | The authors implement a PINN that takes temporal-spatial coordinates (z, t) and physical parameters (e.g., peak power p, sub-pulse amplitudes) as inputs, and outputs the real and imaginary parts of the normalized complex field ... | The model is trained and tested against SSFM (split-step Fourier method) simulation data in a 2D region of [-24T₀, 24T₀] × [0, 4L_D] (or up to 10L_D for SS), using ... | PINN achieves relative L₂ errors of ~10⁻³–10⁻² across various physical effects (GVD, TOD, SPM, SS, IRS), with fundamental soliton achieving the lowest error (3.9×10⁻³). |
| Physics‐Informed Neural Network Method for Forward and Backward ... [15] | The method uses deep neural networks (DNNs) to approximate the concentration, hydraulic head, and hydraulic conductivity fields. The DNNs are trained by minimizing a weighted loss function composed of residuals of the ADE (and ... | The method is tested on 1D and 2D time-dependent and steady-state ADEs with uniform and non-uniform velocity fields, including cases with anisotropic dispersion and ... | PINN achieves sub-1% relative L2 error for forward ADEs across a range of Péclet numbers (Pe), including Pe=628, outperforming some discretization-based methods for Pe>100. |
| Physics-informed laplace neural operator for solving partial ... [16] | PILNO builds on an Advanced Laplace Neural Operator (ALNO) backbone, which decouples transient (pole–residue) and steady-state (FNO-style Fourier multiplier) branches. Training uses a combined loss: data loss (when labels ... | The paper tests PILNO on four PDE benchmarks: Burgers’ equation (IC→solution), Darcy flow (coefficient→solution), reaction–diffusion (IC or forcing→solution), and forced ... | PILNO improves OOD generalization: on Burgers’ equation, when trained on smooth IC (ℓ_train=5.0) and tested on oscillatory IC (ℓ_test=0.5), LNO error is ~23.6% while PILNO is ~7%. |
| SPIKANs: separable physics-informed Kolmogorov–Arnold networks [17] | SPIKANs decompose the solution of an n-dimensional PDE into a sum of products of univariate functions, each approximated by a separate KAN (Eq. 10). Each KAN processes only one input variable at a time (e.g., x_i), and the ... | The paper tests SPIKANs on four benchmark problems: 2D Helmholtz (Dirichlet BVP), 2D steady lid-driven cavity flow (Navier–Stokes), 1D+1 Allen–Cahn (reaction–diffusion), ... | SPIKANs achieve 8× to 287× speedups over PIKANs across all benchmark problems while maintaining or improving accuracy (L2 error). |
| Exactly conservative physics-informed neural networks and deep ... [18] | The method uses a projection-based technique: after training a standard PINN or DeepONet, a final layer solves a constrained optimization problem to project the candidate solution onto the invariant manifold / $$ ... | The method is tested on five dynamical systems: harmonic oscillator (2D), rigid body (3D, two first integrals), double pendulum (4D, 1 first integral), conservative ... | Standard PINNs/DeepONets exhibit strong drift in first integrals over time, leading to spurious damping or non-physical orbits (e.g., open instead of closed phase-space trajectories), while exactly conservative PINNs/DeepONets preserve ... |
| Hamiltonian Deep Neural Networks Guaranteeing Nonvanishing Gradients ... [19] | The paper proposes H-DNNs defined via discretization of time-varying Hamiltonian ODEs: H1-DNNs using Forward Euler (FE) and H2-DNNs using Semi-Implicit Euler (S-IE). For H2-DNNs, the feature vector is split into p and q ... | The paper tests on binary classification benchmarks (Swiss roll, Double moons), MNIST image classification (with convolutional layer + H-DNN + softmax), and CIFAR-10 ... | H2-DNNs guarantee BSM norms ≥ 1 for any depth, preventing vanishing gradients; experiments confirm no BSM norm drops below 1 in a 32-layer H2-DNN. |
| Hamiltonian neural networks for solving equations of motion [20] | The method uses a feed-forward neural network with time t as input, outputting a parametric solution \hat{z}(t) = z(0) + f(t) N(t), where N(t) is the NN output and f(t) enforces initial conditions (f(0)=0). The loss is the mean ... | Tested on a 1D nonlinear (anharmonic) oscillator (H = p²/2 + x²/2 + x⁴/4) and the 2D chaotic Hénon–Heiles system (H = ½(p_x² + p_y²) + ½(x² + y²) + x²y − y³/3). ... | The error in energy stays at about the training error at all times, whereas symplectic Euler conserves a slightly different energy; for equal accuracy Euler needs 100 times the points on the oscillator and 10 times on Hénon-Heiles. |
| Port-Hamiltonian neural networks for learning explicit time-dependent ... [21] | The proposed port-Hamiltonian neural network (pHNN) uses three components: (1) a neural network \mathcal{H}_{	heta_1} taking [\mathbf{q},\mathbf{p}] as input to learn a stationary Hamiltonian; (2) a single-parameter network ... | The paper tests on five systems: (1) simple mass-spring (undamped, unforced), (2) damped mass-spring, (3) forced mass-spring (two variants: simple sinusoidal and ... | pHNN consistently outperforms all other architectures (HNN, TDHNN, baseline NN) in state and energy MSE across all non-autonomous systems (damped, forced, Duffing, relativistic), with especially large gains in chaotic Duffing where it ... |
| Lagrangian Neural Networks [22] | The paper proposes Lagrangian Neural Networks (LNNs) that parameterize the Lagrangian ℒ(q, q̇) with a neural network. Using the Euler-Lagrange equation d/dt ∇_{q̇}ℒ = ∇_qℒ, they derive a closed-form expression for acceleration q̈ ... | Baselines include standard neural ODEs and Hamiltonian Neural Networks (HNNs), both with and without canonical coordinates. | LNNs conserve energy far better than baselines: mean energy discrepancy is 0.4% vs 8% of max potential energy for LNN vs baseline on double pendulum. |
| Simulating Three-dimensional Turbulence with Physics-informed Neural ... [23] | The paper uses a physics-informed neural network (PINN) framework called PirateNet, which combines a residual-adaptive architecture with random weight factorization, Fourier embedding, causal training, self-adaptive loss ... | The method is tested on three canonical benchmarks: 2D Kolmogorov flow (Re=10⁶), 3D Taylor–Green vortex (Re=1600), and 3D turbulent channel flow (Re_τ=395), all ... | PINNs accurately reproduce energy spectra, including k⁻⁵/³ and k⁻³ scaling, in 2D Kolmogorov flow at Re=10⁶. |
| Gaussian Process Port-Hamiltonian Systems: Bayesian Learning with ... [24] | The approach models the unknown Hamiltonian H as a Gaussian Process (GP) with a novel PHS kernel k_phs that enforces the PH structure on the dynamics. Specifically, it places a GP prior on H, then defines the dynamics \dot{x} as ... | The method is tested on a simulated iron-ball-in-inductor system (a 3D nonlinear electromechanical system) with known ground-truth dynamics, using a single noisy ... | GP-PHS samples are guaranteed to be passive and physically correct (energy non-increasing for zero input) almost surely, as proven in Proposition 1. |
| Physics-informed neural networks for the shallow-water equations on ... [25] | The paper uses standard PINNs where the neural network takes (t, λ, θ) as input and outputs (u, v, h), trained to minimize a loss combining PDE residual, initial condition, and (implicitly) boundary conditions. To handle long ... | The method is tested on four standard Williamson benchmark test cases for shallow-water equations on the sphere: (i) linear advection of a cosine bell (α = 0 and α = ... | The single-model PINN fails for long-time integration (12 days), producing excessive numerical diffusion and dissipation of the cosine bell, while the multi-model approach with ≥2 models recovers the wave accurately. |
| Meta-learning PINN loss functions [26] | The method uses gradient-based bi-level meta-learning: in the inner loop, PINNs are trained on tasks from a parametrized PDE distribution using a parametrized loss function ℓ_η; in the outer loop, the loss parameters η are ... | The method is tested on four task distributions: (1) discontinuous function approximation with varying frequencies and noise, (2) advection equation with varying box ... | LAL parametrization consistently outperforms standard and online adaptive losses in function approximation and Burgers/advection tasks, achieving ≥15% lower relative ℓ₂ test error on out-of-distribution tasks. |
| Evolutionary Optimization of Physics-Informed Neural Networks: ... [27] | The paper proposes Evo-PINN, a framework that uses evolutionary algorithms (EAs) to optimize PINNs, including gradient-free EAs (e.g., CMA-ES, NES), memetic algorithms combining EAs with gradient descent, and evolutionary ... | The paper references multiple benchmark problems including convection-diffusion, wave, Navier–Stokes (vortex shedding behind a cylinder), projectile motion under varying ... | Evolutionary algorithms like CMA-ES and NES outperform gradient-based methods (e.g., Adam) in PINN training speed and accuracy, especially for multi-scenario tasks, with transfer natural evolution strategies (tNES) showing faster ... |
| Physics-Informed Neural Network-Based Nonlinear Model Predictive ... [28] | The paper proposes a PINN-MPC method where a Physics-Informed Neural Network (specifically, an LB-TFC-PINN) replaces the traditional nonlinear ODE model in MPC. The PINN is trained using the Theory of Functional Connections (TFC) ... | The method was tested on two trajectory tracking tasks for an AGV in MATLAB R2023b simulations: Task 1 with initial state [0,1.5,0] and reference path x=1.3t^0.5, ... | LB-TFC-PINN converges in training ~10× faster than traditional PINN (loss &lt;10⁻⁴ at 1000 epochs vs 10,000 epochs), and achieves a final loss of 2.8×10⁻⁵ vs 10⁻³. |
| Adaptive Training of Grid-Dependent Physics-Informed ... [29] | The paper proposes a JAX-based implementation (jaxKAN) of PIKANs with adaptive training: (1) an adaptive state transition technique to avoid loss peaks after grid extensions by interpolating optimizer moments instead of resetting ... | The paper tests on four PDEs: Diffusion, Helmholtz, Burgers’, and Allen-Cahn, using 2^12 collocation points for the PDE and 2^6 for boundary conditions, with reference ... | Adaptive networks match or come near the best earlier result with fewer parameters: on Helmholtz 1848 against 15840 parameters, with an error of 0.176% against 0.16%. |
| Embedding hard physical constraints in neural network coarse-graining ... [30] | The paper proposes a physics-embedded Convolutional AutoEncoder (PhyCAE) that enforces ∇·V=0 as a hard constraint by (1) using finite-volume (FV) stencils as fixed, non-trainable CNN kernels to compute spatial derivatives (e.g., ... | The method is tested on a 3D Homogeneous Isotropic Turbulence (HIT) dataset from direct numerical simulation (DNS) on a 128³ grid, with 22 snapshots (≈0–0.75 eddy ... | The PhyCAE enforces ∇·V=0 with divergence ~10⁻⁵ on test data, whereas the standard CAE has divergence ~10⁻²—over two orders of magnitude worse. |
| NeuralPDE: Automating Physics-Informed Neural Networks (PINNs) with ... [31] | NeuralPDE.jl automates PINNs by using symbolic PDE definitions (via ModelingToolkit.jl) and discretizing them into optimization problems. It supports multiple training strategies: GridTraining (fixed grid), StochasticTraining ... | The paper tests on 1-D diffusion, Poisson, Poisson-Nernst-Planck, Burgers', Level-set, Allen-Cahn, and Hamilton-Jacobi-Bellman equations, and compares against analytical ... | Adaptive quadrature-based training strategies (e.g., HCubatureJL, CubatureJLh) achieve low error values and provide error bounds, but can be slower than stochastic/quasi-random methods due to adaptive refinement overhead. |
| Physics-guided Neural Networks (PGNN): An Application in Lake ... [32] | PGNN uses a hybrid-physics-data (HPD) architecture where the output of a physics-based model (GLM) is concatenated with input drivers as features for a neural network. Additionally, it introduces a physics-based loss function ... | The paper uses temperature observations from Mille Lacs Lake (7,072 points, 1981–2016) and Lake Mendota (13,543 points, 1980–2015), with 11 meteorological drivers, and a ... | PGNN achieves RMSE of 0.73°C on Mille Lacs Lake, significantly better than GLM (1.69°C), NN (1.18°C), and PGNN0 (~1.18°C), while being physically consistent (inconsistency ~0). |
| Controlled oscillation modeling using port-Hamiltonian neural networks [33] | The paper proposes port-Hamiltonian neural networks (PHNNs) that embed physical structure as hard constraints: (i) PHNN-S uses the semi-explicit PH-DAE formulation (Eq. 19), parameterizing the Hamiltonian and dissipation via ... | The paper tests on three synthetic oscillatory systems: harmonic (linear, quadratic Hamiltonian, linear dissipation), Duffing (nonlinear Hamiltonian, linear ... | Discrete gradient (DG) outperforms RK2 for all training point counts on nonlinear systems (Duffing and self-sustained), and for low data on harmonic oscillator, especially with small models. |
| QCPINN: quantum-classical physics-informed neural networks for ... [34] | The QCPINN architecture consists of a classical preprocessor, a quantum neural network (QNN) layer implemented as either a continuous-variable (CV) or discrete-variable (DV) quantum circuit, and a classical postprocessor. The QNN ... | The paper tests QCPINN on five benchmark PDEs: Helmholtz, time-dependent 2D lid-driven cavity, 1D wave, Klein-Gordon, and convection-diffusion equations. It compares ... | QCPINN achieves 10–30% of the trainable parameters of classical PINNs while maintaining comparable accuracy and often lower L2 error for certain PDEs. |
| Symplectic learning for Hamiltonian neural networks [35] | The paper proposes Symplectic Hamiltonian Neural Networks (SHNNs) with a modified loss function: instead of comparing the neural network’s symplectic gradient at y₀ to the finite difference (y₁−y₀)/h (as in HNNs using forward ... | The method is tested on three synthetic Hamiltonian systems: (1) harmonic oscillator, (2) nonlinear pendulum, and (3) double pendulum, using datasets of (y₀,y₁) pairs ... | Forward Euler-based HNNs exhibit an artificial lower bound on the loss proportional to h², while SHNNs with symplectic integrators achieve losses that decrease to numerical precision regardless of h. |
| Pseudo-Hamiltonian neural networks with state-dependent external ... [36] | PHNNs model the pseudo-Hamiltonian system dynamics / \dot{x}=(S(x)-R(x))\nabla\mathcal{H}(x)+f(x,t) / by using separate neural networks for the Hamiltonian \hat{\mathcal{H}}_\theta and the external force \hat{f}_\theta, while S and ... | The paper tests PHNNs on two systems: (1) a damped and forced mass-spring system with f(t)=\sin(3t), using 1000–20000 samples of 10-step trajectories (dt=0.01); and (2) ... | For the mass-spring system with time-dependent forcing, PHNNs with state-independent external force (\hat{f}(t)) and a two-network baseline (state-only + time-only) outperform PHNNs with state-dependent \hat{f}(q,p,t) and single-network ... |
| PH-KAN: Port-Hamiltonian Kolmogorov-Arnold Network [37] | The paper proposes PH-KAN, a structure-preserving identification framework where the interconnection matrix J(x), dissipation matrix R(x), Hamiltonian H(x), and input mapping B(x) are parameterized by dedicated KAN blocks. J is ... | The method is tested on a Permanent Magnet Synchronous Motor (PMSM) benchmark in port-Hamiltonian form, using 200 trajectories (10 s, Δt=0.01 s) generated by RK45 ... | PH-KAN achieves lower MSE than PH-MLP for the same number of parameters, confirming favorable scaling in structure-preserving settings. |
| Hybrid State Estimation: Integrating Physics-Informed Neural Networks ... [38] | The approach combines a PINN with a hybrid loss function (data + physics-based loss) and Monte Carlo Dropout for uncertainty estimation, and integrates it into an adaptive UKF that uses dynamic noise covariance estimation ... | The paper tests on synthetic data from a linear motion model (position/velocity tracking over 10 s, Δt=0.1), a double pendulum (nonlinear, chaotic), and a quadcopter ... | The hybrid PINN-UKF framework shows improved state estimation accuracy over EKF and baseline PINN, especially in nonlinear systems like the double pendulum and quadcopter, with uncertainty bounds aligning well with true states. |
| Discovering a reaction-diffusion model for Alzheimer's disease by ... [39] | The approach uses a two-step pipeline: (1) PINNs approximate the solution c(t) and the reaction function f(c) by minimizing a loss that includes data fidelity, PDE residual, and auxiliary terms enforcing KPP constraints (e.g., ... | The method is tested on synthetic data (76 subjects, 4 groups, 4 reaction models from Table 1, 3 time points over 2 years) and real data (76 subjects from ADNI: 46 ... | PINNs with hard-constrained f_φ(c)=c(1−c)e^{g_φ(c)} and auxiliary loss successfully infer the reaction term f(c) on synthetic data, matching ground truth across all four groups (Fig. 2 right). |
| Physics and equality constrained artificial neural networks: ... [40] | The paper proposes Physics and Equality Constrained Artificial Neural Networks (PECANN), a constrained optimization framework using the Augmented Lagrangian Method (ALM). The objective is to minimize the sum of physics loss and ... | The paper tests on forward problems: 2D Poisson (complex irregular domain), 2D Helmholtz, and Klein–Gordon equations; and inverse problems: hydraulic conductivity ... | PECANN is robust across network architectures (conventional, original residual, lean residual), while PINN only converges with the lean residual architecture and still with poor error. |
| Data-driven rogue waves and parameter discovery in the defocusing NLS ... [41] | A PINN with several layers takes position and time and gives the real and imaginary part of the wave; the nonlinear Schrödinger equation with a potential is in the loss. | Training data are generated via Fourier pseudo-spectral methods in MATLAB for the defocusing NLS equation with the given potential V(x,t) under various initial ... | The L2 error improves significantly when increasing collocation points from 5,000 to 50,000 (e.g., from 1.3636e-1 to 9.4481e-2 in Fig. 1 vs Fig. 2). |
| WINO: A weak-form physics informed neural operator for ... [42] | WINO uses a Fourier Neural Operator (FNO) architecture to map level-set geometry, boundary conditions, and loads to displacement fields (and auxiliary fields for Neumann problems). It trains by minimizing squared weak-form ... | The paper tests WINO on five benchmark families: elliptical shape, random shape, plate with a hole, Cook’s membrane, and pressure vessel—both pure Dirichlet and mixed ... | WINO achieves competitive accuracy with φ-FEM-FNO on pure Dirichlet problems while reducing total training time to 15%–70% of φ-FEM-FNO's, because it avoids generating reference solutions. |
| Lax pairs informed neural networks solving integrable systems [43] | The paper proposes Lax pairs informed neural networks (LPNNs), with two variants: LPNN-v1 uses only the Lax pairs equations as constraints in the loss (i.e., residual loss of Lax pairs), while LPNN-v2 adds the compatibility ... | The paper tests LPNNs on six integrable systems: KdV, mKdV, sine-Gordon (SG), nonlinear Schrödinger (NLS), Camassa–Holm (CH), and short pulse (SP) equations, plus ... | LPNN-v1 successfully learns spectral parameters and spectral functions (e.g., λ=1.4812 for CH, λ=0.056701 for mKdV, λ=0.38823+0.018209i for NLS), which standard PINNs cannot do. |
| Neural Networks with Physics-Informed Architectures and Constraints ... [44] | The paper proposes a framework where the system vector field is expressed as a composition of known functions (from physics or system design) and unknown functions parametrized by neural networks. Physics-informed constraints on ... | The paper tests on a double pendulum (4D, no control) and a suite of high-dimensional robotic systems (up to 143D state, 10D control) simulated in Brax, including Ant, ... | Incorporating known structure (e.g., mass matrix, Jacobian, friction laws) reduces testing loss by up to two orders of magnitude compared to a plain baseline. |
| SPINN: Sparse, Physics-based, and partially Interpretable Neural ... [45] | SPINN re-expresses meshless approximations (e.g., RBF expansions) as a sparse DNN: a mesh encoding layer computes distances to nodes, a kernel layer applies basis functions (RBF, softplus hat, or a small DNN kernel), and a final ... | The paper tests SPINN on ODEs (Dirichlet, Neumann, large gradients, highly oscillatory), 2D PDEs (Poisson, square slit, irregular domains), time-dependent PDEs (heat, ... | SPINN with 100 nodes solves a highly oscillatory ODE (ODE 14) in O(10^4) iterations, while PINN with 5×200 neurons fails to converge after 10^7 iterations. |
| Deep Lagrangian Networks: Using Physics as Model Prior for Deep ... [46] | DeLaN uses a feedforward network with three heads: one for the diagonal entries l_d of a lower-triangular matrix L(q), one for off-diagonal entries l_o, and one for the gravitational term g(q). The inertia matrix is approximated ... | The paper tests DeLaN on a simulated 2-dof robot drawing 20 characters and cosine trajectories, and on the physical 7-dof Barrett WAM executing cosine trajectories; ... | DeLaN achieves lower offline MSE than FF-NN on test data, especially with small training sets (Fig. 4d). |
| Stable Port-Hamiltonian Neural Networks [47] | The method parameterizes a port-Hamiltonian system (Equation 3) using neural networks for the Hamiltonian ℋ, structure matrix J, dissipation matrix R, and input matrix G. The Hamiltonian is modeled as a fully input convex neural ... | The paper tests on four datasets: (1) synthetic spinning rigid body (Euler’s rotation equations), (2) real cascaded tanks fluid-level control system, (3) thermal food ... | The learned model is globally stable by construction, asymptotically if there are losses in every direction; on a spinning rigid body it follows the true loss of energy closely, while the unconstrained port-Hamiltonian network and the neural ODE do not. |
| NSGA-PINN: A Multi-Objective Optimization Method for Physics-Informed ... [48] | The NSGA-PINN framework treats PINN training as a multi-objective optimization problem where each loss component (residual, initial, boundary, data) is an objective. It uses NSGA-II to evolve a population of PINNs: non-dominated ... | The paper tests NSGA-PINN on inverse ODE (pendulum) and PDE (Burgers equation) problems, with and without Gaussian noise (σ=0.1 for pendulum, σ=0.2 for Burgers), ... | For the noise-free Burgers equation, NSGA-PINN halves the total loss (0.0003 → 0.0002) and reduces residual loss by 50% (0.0002 → 0.0001). |
| Hamiltonian-based Neural ODE Networks on the SE(3) Manifold For ... [49] | The paper designs a neural ODE network whose structure encodes Port-Hamiltonian dynamics over the SE(3) manifold. It uses four neural networks to approximate the inverse generalized mass blocks, potential energy, and input ... | The method is tested on three systems: (1) a pendulum in OpenAI Gym, converted to SO(3) pose; and (3) an under-actuated Crazyflie quadrotor in PyBullet, using 18 ... | Energy conservation is verified: the Hamiltonian remains constant along trajectories with zero control input, confirming the model’s physics-consistent structure. |
| Physics-Informed Neural Operator for Electromagnetic Inverse ... [50] | The framework uses a neural operator (FNO, U-FNO, or F-FNO) to map encoded spatial coordinates to induced current distributions, while dielectric contrast is represented as a learnable tensor. A hybrid loss function combines ... | The method is tested on three synthetic targets (Austria-shaped, cylindrical, and MNIST digit) using 2D TMz scattering simulations with 16 sources and 32 receivers on a ... | PINO consistently outperforms all baseline methods across noise levels, achieving SSIM ≥0.9166 and RMSE ≤0.0488 at 10% noise with FNO, while CSI drops to SSIM=0.6180 and RMSE=0.1253. |
| Neural Tangent Kernel Analysis to Probe Convergence in ... [51] | The paper derives the Neural Tangent Kernel (NTK) for cKANs in a standard supervised setting, then extends the analysis to physics-informed settings (cPIKANs) by incorporating PDE residuals into the loss. It analyzes the spectral ... | The paper tests on four representative PDEs: 1D diffusion (D=0.1), 2D Helmholtz (κ=1), Allen–Cahn (D=10⁻⁴), and forced vibration (Euler–Bernoulli beam with damping), ... | cPIKAN achieves significantly higher accuracy and faster convergence than PINNs, with relative L2 error 2.18e-3 vs PINN-I’s 8.62e-3 (≈4× better) and PINN-II’s 1.46e-2 (≈7× better) on diffusion equation, linked to more stable and broader ... |
| Data-Guided Physics-Informed Neural Networks for Solving Inverse ... [52] | The DG-PINN framework consists of two distinct phases: a pre-training phase where only the data loss (L_d) is minimized using the Adam optimizer, followed by a fine-tuning phase where the full composite loss (L = L_r + L_i + L_b ... | The method is tested on inverse problems for the 1D heat equation (β² unknown), 1D wave equation (c unknown), Euler–Bernoulli beam equation (α unknown), and 2D ... | DG-PINNs achieve comparable or better accuracy than PINNs while being significantly faster: 6× speedup for heat, wave, and beam equations, and ~9× for Navier–Stokes. |
| Machine learning in cardiovascular flows modeling: Predicting ... [53] | The authors use deep neural networks (7 hidden layers, 100 neurons each, tanh activation) to approximate the solution of a 1D reduced-order blood flow model (mass and momentum conservation, plus a pressure-area constitutive ... | The method is tested on synthetic data generated by a Discontinuous Galerkin solver for a Y-shaped bifurcation (3 vessels, 1 bifurcation), an idealized pelvic network (7 ... | PINNs with non-dimensionalization and normalization successfully predict pressure from velocity and area measurements without direct pressure data, achieving relative L2 errors around 3–7% on synthetic data and ~4% on clinical data. |
| Stochastic Port-Hamiltonian Neural Networks: Universal Approximation ... [54] | The paper proposes SPH-NNs, where the Hamiltonian Hθ is parameterized by a feedforward neural network, and the drift is constructed in port-Hamiltonian form: [J(x)−R(x)]∇Hθ(x), with J(x) enforced as skew-symmetric (J=−J⊤) and ... | The method is tested on three canonical stochastic oscillators: a linear mass-spring oscillator, the Duffing oscillator, and the Van der Pol oscillator, with noise ... | SPH-NNs achieve significantly lower long-horizon energy error than MLP baselines across all three benchmarks; for the Duffing oscillator, SPH-NN-IB reduces mean energy error from 0.083 (Baseline) to 0.005. |
| Port-Hamiltonian Architectural Bias for Long-Range Propagation in ... [55] | A graph network whose node states follow port-Hamiltonian equations, so that information is kept over many layers. | The paper tests on synthetic tasks (Carbon-60 molecule for numerical simulation, line/ring/crossed-ring graphs for graph transfer), graph property prediction (diameter, ... | Energy is preserved in the purely conservative PH-DGN: the energy difference oscillates around zero and is well preserved even with thousands of layers (up to 1000 layers). |
| Port-Hamiltonian neural networks with output error noise models [56] | The paper proposes OE-pHNNs, where the continuous-time dynamics are modeled as a port-Hamiltonian system with state-dependent matrices Jθ(x), Rθ(x), Gθ(x), and Hamiltonian Hθ(x), all parameterized as neural networks. The ... | The method is tested on a simulated two-coupled mass-spring-damper (MSD) system with cubic nonlinearity and on a real experimental cascaded-tanks benchmark with 1024 ... | On a real benchmark of two water tanks the error is 0.28, third after a grey-box model (0.19) and a general black-box model (0.22). |
| Physics-Informed Holomorphic Neural Networks (PIHNNs): Solving 2D ... [57] | The method uses two independent complex-valued holomorphic neural networks (HNNs) to approximate the holomorphic potentials φ and ψ in the Kolosov-Muskhelishvili representation (Eq. 3). The network architecture is a simple MLP ... | The method is tested on five benchmark problems in 2D linear elasticity: (1) circular ring under uniform pressure (analytical solution), (2) plate with circular hole ... | Errors of the three stresses are 13 to 21% lower than those of a PINN trained ten times longer (73 s against 724 s). |
| Higher-order-ReLU-KANs (HRKANs) for Solving Physics-informed Neural ... [58] | The paper proposes Higher-order-ReLU (HR) activation functions defined as v_{m,i}(x)=\text{ReLU}(e_{i}-x)^{m}\times\text{ReLU}(x-s_{i})^{m}\times c_{m}, with normalization constant c_{m}=\left(\frac{2}{(e_{i}-s_{i})}\right)^{2m}. ... | Baselines are KAN (B-splines) and ReLU-KAN ('square of ReLU'), each trained 10 times on the same GPU with Adam optimizer (3000 epochs, α=0.05). | HRKANs achieve dramatically lower test MSE than KAN and ReLU-KAN on both PDEs: Poisson (0.0434% vs 2.18% and 6.80%), Burgers (0.229% vs 0.575% and 1.48%). |
| Self-Adaptive Physics-Informed Neural Networks [59] | The paper proposes Self-Adaptive PINNs (SA-PINNs), where trainable, nonnegative weights λ are applied per training point via a soft multiplicative mask function m(λ) in the loss function. The network weights w are minimized while ... | The method is tested on five benchmark PDEs: viscous Burgers (1D), Helmholtz (2D steady), Allen-Cahn (1D stiff reaction-diffusion), 2D Burgers (2D+time), and a 1D wave ... | SA-PINN achieves significantly lower L2 error than baseline PINN and other adaptive methods on stiff problems like Allen-Cahn: SA-PINN L2 error = 2.1e−2 ± 1.21e−2 vs. time-adaptive method = 8.0e−2 ± 0.56e−2. |
| Adaptive activation functions accelerate convergence in deep and ... [60] | The paper introduces a scalable hyper-parameter 'a' (with optional scaling factor 'n') into standard activation functions (tanh, sigmoid, ReLU, Leaky-ReLU), making them adaptive: σ(na·L_k(x^{k-1})). This hyper-parameter is ... | The paper tests on synthetic data from exact analytical solutions of PDEs: smooth functions (e.g., u(x) = (x^3−x)sin(7x)/7 + sin(12x)), smooth Burgers solution at ... | Adaptive activation with n=5 captures all frequencies in ~400 iterations for Klein–Gordon, whereas fixed activation needs >1500 iterations. |

**Time and cost as the papers print them, with the conditions each figure holds under. Rows are not comparable with one another unless these agree.**

| Method | Result | How, on what | Against |
|---|---|---|---|
| M4 [1] | training time for Klein-Gordon (M4): 1040 sec | measured, Lenovo X1 Carbon ThinkPad laptop with an Intel Core i5 2.3GHz processor and 8Gb of RAM memory | M1: 200 |
| W-PINN against PINN (depth=2) [2] | shorter training: 2.8 x | measured, NVIDIA RTX A6000 | PINN (depth=2): 20.6 |
| W-PINN vs PINN (depth=64) [2] | shorter training: 7.4 x | measured, NVIDIA RTX A6000 | PINN (depth=64): 288.4 |
| W-PINN, high-gradient heat problem [2] | training: 4.5 min | measured, NVIDIA RTX A6000 | MMPINN-DNN: 11.02; SA-PINN: 66.75 |
| Neural Port-Hamiltonian (pH) controller [5] | training, six robots: 10 minutes | measured, Bizon ZX5000 G2 workstation | not stated |
| Neural Port-Hamiltonian (pH) controller [5] | training, six-unit grid: 1.5 hours | measured, Bizon ZX5000 G2 workstation | not stated |
| PINN on Poisson, 128 × 128 [8] | training: 6,380 s | measured, dual-core Intel i5 laptop | conjugate gradients: 92.28 s |
| NeuralFoil [9] | speedup over XFoil: 8 x | measured, AMD Ryzen 7 5800H laptop CPU | XFoil |
| NeuralFoil xxxlarge [9] | single-run runtime: 6.1 ms | measured, AMD Ryzen 7 5800H laptop CPU | XFoil: 73 |
| Physics-informed neural network (PINN) [11] | training time for Burgers' continuous-time PINN: 60 seconds | measured, single NVIDIA Titan X GPU | not stated |
| PIKAN [12] | inference time per trajectory: 0.024 s | measured, Intel Xeon(R) Gold 6248R CPU @3.00 GHz × 48 | ode45: 0.017 |
| PINN [14] | multiplications for PINN at 10L_D: 3.11e9 | estimated | SSFM: 2.14e10 |
| PINN [14] | multiplications, training left out: 14.6 % | estimated | SSFM |
| PILNO [16] | wall-clock training time: 6039 s | measured, RTX 4090 (24 GB) | LNO: 459 |
| PILNO [16] | wall-clock training time: 3299 s | measured, A100 (40 GB) | LNO: 612 |
| SPIKAN (a) vs PIKAN (a) [17] | training speedup factor: 7.8 × | measured, Nvidia T4 GPU | PIKAN (a): 20.75 |
| SPIKAN (b) vs PIKAN (b) [17] | training speedup factor: 48.6 × | measured, Nvidia T4 GPU | PIKAN (b): 132.63 |
| symplectic Euler against the network [20] | time points needed for the same error, oscillator: 100 × | estimated | Hamiltonian NN |
| symplectic Euler against the network [20] | time points needed for the same error, Hénon-Heiles: 10 × | estimated | Hamiltonian NN: K=100 |
| PINN (various) [25] | training time per model: 5 min to 5 hours | measured, single NVIDIA V100 GPU | not stated |
| Baldwinian-PINN [27] | less computing time, one diffusion-reaction test: 700 x | measured | other meta-learning PINN methods |
| Baldwinian-PINN [27] | prediction time per task: 2 seconds | measured | other meta-learning PINN methods |
| LB-TFC-PINN-MPC [28] | simulation time for LB-TFC-PINN-MPC: 35.2 s | measured in simulation, quad-core 2.9 GHz CPU, 16 GB RAM | RK4-based nonlinear MPC: 101.6 |
| jaxKAN (PIKAN) [29] | training time per epoch: 2.6 ms | measured, NVIDIA GeForce RTX-4070 12GB | pykan (vanilla KAN): 189 |
| jaxKAN (PIKAN) [29] | training time per epoch: 2.8 ms | measured, NVIDIA GeForce RTX-4070 12GB | pykan (vanilla KAN): 237 |
| QCPINN (Angle-Cascade) on Cavity [34] | time per iteration: 0.36 sec | measured, CPU (6148 cores, 2.40 GHz, 192 GB RAM) | PINN (Model-1): 0.01 |
| QCPINN vs PINN [34] | overhead factor: 15 to 40 × | estimated, CPU (6148 cores, 2.40 GHz, 192 GB RAM) | PINN |
| NOWS (WINO warm start) [42] | NOWS wall-clock time for φ-FEM solve (elliptical): 0.47 s | measured, single NVIDIA RTX 4090 GPU | φ-FEM without it: 2.44 |
| SPINN [45] | wall-clock time for ODE with highly oscillatory solution: 216 seconds | measured, CPU | PINN: 1047 |
| SPINN [45] | wall-clock time for Navier-Stokes lid-driven cavity: 825 seconds | measured, Intel i7 CPU | PySPH: 517 |
| cPIKAN [51] | time per iteration: 6 ms | measured, NVIDIA RTX 6000 Ada | PINN-I |
| cPIKAN (2 subs) [51] | time per iteration: 20 ms | measured, NVIDIA RTX 6000 Ada | cPIKAN (1 sub): 40 |
| DG-PINN [52] | training time for heat equation: 4.26 min | measured | PINN: 26.83 |
| DG-PINN [52] | training time for wave equation: 4.57 min | measured | PINN: 28.57 |
| Windkessel calibration (per outlet) [53] | Windkessel parameter calibration time: 10 minutes | measured, Thinkpad P52s (Intel i7-8650U, 32 GiB RAM, NVIDIA Quadro P500 2GiB) | not stated |
| PIHNN [57] | training time for PIHNN on clamped plate under shear: 73 s | measured, i7-1365U 1.80GHz CPU | PINN-100: 71; PINN-1000: 724 |
| PIHNN [57] | training time for PIHNN on clamped rail under compression: 500 s | measured, i7-1365U 1.80GHz CPU | not stated |
| baseline PINN (wave, no SGD) [59] | training time per epoch (wave, no SGD): 879.97 ms | measured, not stated | not stated |
| self-adaptive PINN, wave equation [59] | training: 1207.85 s | measured, V100 GPU | fixed weights: 1012.06; plain PINN: 1057.04 |

What a gain is worth shows beside the strongest other method, not the weakest. For each paper the table below has its own best figure and the best of the methods it compares with, taken from the paper's text and compared by software; the best of each may be of different sizes, or on different hardware, as the brackets say. Rows that compared unlike things were corrected or taken out by hand. A better figure against the strongest method shown in a paper is not yet one against a classical solver.

**Each paper's method beside the strongest other in the paper itself.**

| Paper | Quantity | How it was obtained | Its own best | Strongest other | Better |
|---|---|---|---|---|---|
| [1] | relative L2 error, fraction (Klein-Gordon equation) | measured | M4: 2.81e-03 | M1: 1.79e-01 | its own, 63.7 times |
| [1] | relative L2 error, fraction (Flow in a lid-driven cavity (streamfunction-pressure representation)) | measured | M4: 3.42e-02 | M1: 2.71e-01 | its own, 7.9 times |
| [2] | relative L₂ error, dimensionless (Example 3.1 (ε=1/128)) | measured | W-PINN (Gaussian): 5.3e-04 (NVIDIA RTX A6000) | Gabor PINN: 8.7e-2 (NVIDIA RTX A6000) | its own, 164 times |
| [2] | training time, seconds (Example 3.1 (ε=1/16)) | measured | W-PINN (Mexican hat): 6.2 (NVIDIA RTX A6000) | PINN: 20.6 (NVIDIA RTX A6000) | its own, 3.3 times |
| [2] | relative L₂ error (Example 3.5, high-gradient heat problem) | measured | W-PINN: 2.56e-4 | MMPINN-DNN: 5.01e-4 | its own, 2.0 times |
| [6] | RMSE, % (SOH estimation) | measured | PINN: 1.32 | Only Data: 3.48 | its own, 2.6 times |
| [7] | L2 error, % (1D phase field) | simulated | DEM: 2.88 | Collocation: 70.6 | its own, 24.5 times |
| [8] | time to solve, s (Poisson equation) | measured | PINN: 6,380 | conjugate gradients: 92.28 | **the other**, 69 times |
| [12] | median relative L2 error of rotor angle prediction, % (SMIB system) | measured | PIKAN-II: 0.633 | PINN-II: 0.800 | its own, 1.3 times |
| [12] | training time per iteration, ms/iter (SMIB system) | measured | PIKAN-I: 87.5 (Intel Xeon(R) Gold 6248R CPU @3.00 GHz × 48) | PINN-I: 0.54 (Intel Xeon(R) Gold 6248R CPU @3.00 GHz × 48) | **the other**, 162 times |
| [13] | ME ± SDE, mmHg (SBP estimation on 15 participants) | measured | PINN: 1.3 ± 7.6 | CNN: 1.8 ± 14.4 | its own, 1.4 times |
| [16] | relative L2 error (reaction-diffusion Task B) | measured | PILNO: 2.563e-2 (A100 (40 GB)) | LNO: 1.229e-1 (A100 (40 GB)) | its own, 4.8 times |
| [16] | relative L2 error (Burgers’ equation) | measured | PILNO: 1.420e-2 (RTX 4090 (24 GB)) | LNO: 9.386e-2 (RTX 4090 (24 GB)) | its own, 6.6 times |
| [17] | L2 error, % (2D Helmholtz equation) | measured | SPIKAN (a): 1.29 (Nvidia T4 Tensor Core GPU) | PIKAN (b): 15.73 (Nvidia T4 Tensor Core GPU) | its own, 12.2 times |
| [17] | L2 error, % (2D steady lid-driven cavity flow) | measured | SPIKAN (b): 5.83, 7.18, 29.55 (Nvidia T4 Tensor Core GPU) | PIKAN: 9.73, 11.80, 48.71 (Nvidia T4 Tensor Core GPU) | its own, 1.7 times |
| [26] | relative ℓ2 test error (rl2), % (discontinuous function approximation (OOD)) | measured | LAL 4: 17 | MSE: 20 | its own, 17.6% |
| [28] | simulation time, s (AGV trajectory tracking (Task 1 and Task 2)) | measured | LB-TFC-PINN-based nonlinear MPC: 35.2 (quad-core 2.9 GHz CPU, 16 GB RAM) | RK4-based nonlinear MPC: 101.6 (quad-core 2.9 GHz CPU, 16 GB RAM) | its own, 2.9 times |
| [30] | absolute divergence (3D HIT turbulence coarse-graining) | measured | PhyCAE: 1e-5 | CAE: 1e-2 | its own, 1000 times |
| [32] | Test RMSE, °C (Mille Lacs Lake) | measured | PGNN: 0.73 (Keras/TensorFlow) | NN: 1.18 (Keras/TensorFlow) | its own, 1.6 times |
| [32] | Test RMSE, °C (Lake Mendota) | measured | PGNN: 1.79 (Keras/TensorFlow) | PGNN0: 1.93 (Keras/TensorFlow) | its own, 7.8% |
| [34] | relative L2 error, % (Helmholtz equation) | measured | QCPINN: 6.69 (CPU (6148 cores, 2.40 GHz)) | PINN: 12.12 (CPU (6148 cores, 2.40 GHz)) | its own, 1.8 times |
| [34] | time per iteration, sec (Helmholtz equation) | measured | QCPINN: 0.17 (CPU (6148 cores, 2.40 GHz)) | PINN: 0.002 (CPU (6148 cores, 2.40 GHz)) | **the other**, 85.0 times |
| [43] | training time, s (KdV equation) | measured | LPNN-v1: 64.6287 (TensorFlow-cpu 1.15) | PINN: 200.5237 (TensorFlow-cpu 1.15) | its own, 3.1 times |
| [43] | training time, s (CH equation) | measured | LPNN-v1: 148.1191 (TensorFlow-cpu 1.15) | PINN: 819.0868 (TensorFlow-cpu 1.15) | its own, 5.5 times |
| [45] | L∞ error, dimensionless (Lid-driven cavity (Navier-Stokes)) | measured | SPINN (300 nodes): 0.012010 (Intel i7 CPU) | PySPH (50×50 particles): 0.042251 (Intel i7 CPU) | its own, 3.5 times; the paper calls the accuracy similar at another setting |
| [45] | execution time, seconds (ODE with highly oscillatory solution (Eq. 14)) | measured | SPINN (Gaussian kernel): 216 (CPU) | PINN (5 layers, 200 neurons): 1047 (CPU) | its own, 4.8 times |
| [47] | RMSE, K (thermal food processing surrogate) | measured | sPHNN: 1.170 | bPHNN: 1.572 | its own, 1.3 times |
| [47] | RMSE, K (food heating, 15% noise) | measured | sPHNN: 2.595 | bPHNN: 2.828 | its own, 9.0% |
| [48] | loss (inverse pendulum without noise) | measured | NSGA-PINN: 1.9760e-06 | ADAM: 1.935e-04 | its own, 97.9 times |
| [48] | loss (inverse pendulum with noisy data) | measured | NSGA-PINN: 0.0124 | ADAM: 0.017 | its own, 1.4 times |
| [50] | SSIM (with-phase data inversion at 3 GHz, 10% noise) | measured | Proposed (FNO): 0.9166 (18 vCPUs (AMD EPYC 9754) + NVIDIA RTX 4090D) | Physics-Net: 0.8522 (18 vCPUs (AMD EPYC 9754) + NVIDIA RTX 4090D) | its own, 7.6% |
| [50] | RMSE (with-phase data inversion at 3 GHz, 10% noise) | measured | Proposed (FNO): 0.0488 (18 vCPUs (AMD EPYC 9754) + NVIDIA RTX 4090D) | Physics-Net: 0.0625 (18 vCPUs (AMD EPYC 9754) + NVIDIA RTX 4090D) | its own, 1.3 times |
| [51] | per-iteration computation time, ms (Diffusion equation (Experiment 4.1)) | measured | cPIKAN: 6 (NVIDIA RTX 6000 Ada GPU) | PINN-I: 2 (NVIDIA RTX 6000 Ada GPU) | **the other**, 3.0 times |
| [51] | per-iteration computation time, ms (Forced vibration equation (Experiment 4.4)) | measured | cPIKAN (8 subdomains): 74 (NVIDIA RTX 6000 Ada GPU) | PINN (8 subdomains): 16 (NVIDIA RTX 6000 Ada GPU) | **the other**, 4.6 times |
| [52] | training time, min (heat equation inverse problem) | measured | DG-PINN: 4.26 | PINN: 26.83 | its own, 6.3 times |
| [52] | training time, min (wave equation inverse problem) | measured | DG-PINN: 4.57 | PINN: 28.57 | its own, 6.3 times |
| [55] | MAE (Peptides-struct) | measured | PH-DGN: 0.2465 ±0.0020 (NVIDIA A100 GPUs) | SWAN: 0.2485 ±0.0009 (NVIDIA A100 GPUs) | its own, 0.8% |
| [56] | test RMS (cascaded tanks benchmark) | measured | OE-pHNN (this study): 0.28 | Grey-Box: 0.19 | **the other**, 1.5 times |
| [57] | L2 error of stress σxx, MPa (Clamped plate under shear (irregular BCs)) | measured | PIHNN: 0.732 | PINN-1000: 0.929 | its own, 1.3 times |
| [57] | L2 error of stress σyy, MPa (Clamped plate under shear (irregular BCs)) | measured | PIHNN: 1.294 | PINN-1000: 1.487 | its own, 14.9% |
| [58] | test MSE, % (Poisson equation) | measured | HRKAN: 0.0434 (same GPU) | ReLU-KAN: 2.18 (same GPU) | its own, 50.2 times |
| [58] | training time, second (Poisson equation) | measured | HRKAN: 27.9 (same GPU) | KAN: 109 (same GPU) | its own, 3.9 times |
| [59] | L2 error, fraction (wave equation, with re-sampling) | measured | self-adaptive: 0.0295±0.0070 (V100 GPU) | fixed weights: 0.2079±0.0624 (V100 GPU) | its own, 7.0 times |
| [59] | L2 error, fraction (wave equation, without re-sampling) | measured | self-adaptive: 0.8105±0.1591 (V100 GPU) | plain PINN: 0.3792±0.0162 (V100 GPU) | **the other**, 2.1 times |
| [60] | relative L2 error (Sine-Gordon inverse problem) | measured | Adaptive activation function with n=5: 9.93412e-04 | Fixed activation: 1.923454e-03 | its own, 1.9 times |
| [61] | energy error on a real pendulum, thousandths | measured | HNN: 14 | ordinary network: 390 | its own, 28 times |
| [61] | error of the prediction on a real pendulum, thousandths | measured | HNN: 6.0 | ordinary network: 2.2 | **the other**, 2.7 times |

How the networks are trained is not shown as a table: with few exceptions, such as the evolutionary methods of [27], they are trained by gradients.

These papers were read as preprints although a journal has published them. The figures below are those here; where the published abstract has others, the published version is the one to cite.

**Preprints whose published abstract has figures that our notes on the preprint do not have.**

| Paper | Read | Published as | Only in the published abstract |
|---|---|---|---|
| Physics-Informed Kolmogorov-Arnold Networks for Power System Dynamics [12] | arXiv:2408.06650 | doi:10.1109/oajpe.2025.3529928 | PIKANs can achieve higher accuracy while utilizing only 50% of the network size required by conventional PINNs |
| Adaptive Training of Grid-Dependent Physics-Informed ... [29] | arXiv:2407.17611 | doi:10.1109/access.2024.3504962 | decreasing the L2 error relative to the reference solution by up to 43.02%; our methodology approaches or surpasses the results obtained from architectures that utilize up to 8.5 times more parameters |

## 5. Agreement, disagreement and gaps

### Where the papers agree

- A penalty in the loss does not guarantee the physics. This is said by work on conservation [18], on training [1, 4] and on theory [3], and it is the reason given for hard constraints [30, 47].
- Training, not the size of the network, limits PINNs [1, 3, 4]. Methods that change the problem to be trained, by time segments [4, 25] or by a better form of the solution [2, 57], bring the largest gains.
- Physics helps most when data are few. This holds for PINNs [6, 13], neural operators [16] and port-Hamiltonian models [33, 47].
- The time integrator is part of the model. Structure in the network is spoiled by a scheme that ignores it [5, 33, 35, 36].

### Where they disagree

- *Whether Hamiltonian structure itself improves the prediction.* [47] and [21] report clear gains. [36] attributes most of its gain on one system to something else, [33] finds that it depends on the system, and [61] finds better energy but not better one-step error.
- *Whether structured models win on real data.* On two connected water tanks, a grey-box and a black-box model beat the port-Hamiltonian one in [56], while [47] reports good results for its own model on tank data against other baselines. The two papers do not use the same set-up, so this is not a contradiction, but it is not a confirmation either.
- *Whether PINNs save time.* [8], [12] and [45] measured a classical method that was faster; [14] and [28] report the opposite. The difference is mostly whether training is counted and whether the network is used once or many times.
- *Whether Kolmogorov-Arnold networks are worth their cost.* They are more accurate for their size [29, 51], but slower per step unless specially built [17, 51].

### Open questions

- How do port-Hamiltonian models do on real machines, with friction that changes, sensors that miss and noise that is not simple? Of the papers read that learn such structured models, [46], [47], [56] and [61] use measured data, mostly small sets.
- How should the structure be chosen when it is not known? [24] needs its form beforehand, and [47] allows only one equilibrium, so a system with several resting states does not fit it.
- Does stability of the learned parts carry over when dozens of them are joined and trained together? The examples in [5] have six units.
- Can the error of a trained network be bounded in practice, not only in theory? [3] shows what such a bound needs, among other things a stable equation.
- Would the ranking of methods hold under one common test? Each paper chooses its own problems, sizes and baselines.

## 6. Directions and perspectives

### Directions for development

- **Port-Hamiltonian models of real machines:** the theory is ahead of the evidence. Stable models [47] and noise-aware training [56] should be tested on the same measured data against a grey-box and a good black-box model. If they do not win when data are few, or outside the training range, the structure is not worth its limits.
- **Known physics first, network for the rest:** putting in what is known gave about 100 times lower loss in [44], and grey-box modelling won in [56]. This is the safest starting point for engineering.
- **Networks as helpers of classical solvers:** a first guess from a neural operator cut the solving time from 2.44 to 0.47 s, training not counted [42], and a hybrid was on a par with a classical solver [8]. The accuracy stays that of the solver, which removes the main objection to PINNs.
- **Controllers that are stable by construction:** training without constraints and without losing stability [5] fits learning on a real system, because a bad intermediate controller stays bounded. What is missing is a test on hardware.
- **Building from parts:** learning components separately and joining them through ports would allow models to be reused. The proof exists for one class [24]; a demonstration on a larger learned system was not found among the papers read.
- **Certified guarantees:** the proofs in [5], [24], [47] and [54] are on paper and concern the ideal equations, while a computer runs a rounded, discrete version. Checking the conditions of a trained model by software, for instance that R ≥ 0 and that the time step keeps the energy balance, is a natural link to formal verification. This is a suggestion of this study; none of the papers named here did it.

### Perspectives

In the near term, PINNs may settle into the tasks where they already have an advantage: unknown parameters, incomplete data, and problems solved many times with small changes. For a single forward problem with a good classical solver there is little reason to expect a change.

In the longer term, port-Hamiltonian learning could become a common language for models of machines, grids and robots, because it covers energy, loss, control and connection together. This depends on results on real hardware and on systems larger than those tested so far.

Three things could prove this wrong. General black-box models with more data may simply predict better, as one did in [56]. The gain may come from simpler parts of the design, as [36] suggests. And the structure may not fit systems with several resting states, changing friction or active parts that produce energy.

## 7. What can be implemented now

What a small team could build now with one GPU server or less, the readiest first. Nothing here was built or tried in this study; the needs, first steps and limits are suggestions, to be weighed by an engineer. Every first step includes a classical or simple baseline, because the papers often leave it out.

**What can be implemented now: what, on what evidence, with what, and how to begin.**

| What | Evidence | Needs | First step | Not yet shown | Readiness |
|---|---|---|---|---|---|
| Estimating unknown parameters of a known equation from few measurements, with a PINN | Data first, physics later: 4.26 against 26.83 min on an inverse heat problem [52]; batteries: 1.32% error against 3.48% from data alone [6] | one GPU or a good processor; open tools [31]; a known equation | Repeat one inverse problem and compare with least squares around a classical solver; go on only if the PINN wins with sparse or noisy data | that it beats classical estimation; no such comparison was found in [52] and [6] | ready |
| A stable port-Hamiltonian model of one machine or process that loses energy | Error 1.170 K against 1.572 for the strongest other model [47]; but on real tanks another such model came behind a grey-box one, 0.28 against 0.19 [56] | a processor or one GPU; measured inputs and outputs; someone who knows the machine | Take the public water-tank data; compare with a linear, a grey-box and a black-box model on the same split | a clear win on real data; systems with several resting states | needs adaptation |
| A model with the known mechanics put in and only the rest learned | Known structure lowered the loss about 100 times, code public [44]; real robot arm: better at faster motions than trained on [46] | one GPU; the known equations; joint positions, velocities and torques | Learn only friction on one motor or arm; test at speeds outside the training data | behaviour with contact, wear and changing load | needs adaptation |
| A neural first guess for a classical solver that is run many times | Solving time 0.47 s against 2.44 s, training not counted, with the solver's own accuracy [42] | one GPU; an existing solver; a family of similar problems | Measure total time, training included, and find the number of runs after which it pays | three-dimensional and non-smooth problems | needs adaptation |
| A small test bench for integrators and structure | Euler training has a floor in the loss [35]; learned friction was 45.70 times the true value with Euler steps, 1.24 times with a symmetric scheme [36] | a laptop; simulated data | Same network, four integrators, with and without structure, on a pendulum with friction and noise | nothing new is claimed; it shows a team what the structure gives on its own problem | ready |
| A controller that is stable for any weights | Six robots trained in about 10 minutes, in simulation [5] | one GPU; control engineering; a simulator, later a safe test stand | Reproduce the robot example, then change the model and see whether stability holds | any test on hardware; delay and limits of real motors | experimental |

**Not worth starting with now.** Replacing a good classical solver for a single forward problem [8]; quantum layers, which so far are simulated and slower [34]; and turbulence in three dimensions, which has been shown [23] but at a higher cost than conventional solvers.

**A suggested order for Quanterall.** Begin with the test bench and the machine model, because they use the same code and answer the main question: whether structure helps on real data. Then add the controller. The check of a trained model's guarantees in Lean 4 would join this topic with the company's interest in formal verification; it should start with one small model and one property, passivity.

## 8. Calculations redone

30 calculations and identities that the papers read in full, or our own works, state were redone in exact arithmetic from the numbers they print: 27 hold, 2 hold within the rounding of those numbers, 1 differ, 0 could not be settled. Lean 4 certified 28 of them; the statements and proofs are in checks.lean.

This shows that a stated result follows from the stated numbers, not that the numbers are right or mean what the paper says of them. The model chose which numbers belong to a claim: a difference may be its misreading, and is to be looked up in the paper before anything is concluded.

Looked up by hand: the one that "differs" is a misreading by the model, which left out brackets; (20 − 17)/20 is 15%, as the paper says.

**The calculations, as they were read, and what came of them.**

| Paper | Claim | Read as | Result |
|---|---|---|---|
| [26] | 15% improvement over MSE | 20-17/20*100 = 15 | **differs**, certified by Lean; the printed numbers give -65 |
| [2] | speed-up ratio at depth 64 | 288.4/38.7 = 7.4 | holds within rounding; the printed numbers give 7.45220 |
| [48] | relative loss reduction in Burgers (noisy) | (0.0526 - 0.0479) / 0.0526 * 100 = 9.0 | holds within rounding; the printed numbers give 8.93536 |
| [5] | Training epochs per second for robot experiment | 1000 / (10*60) = 1.67 | **holds**, certified by Lean; the printed numbers give 1.66667 |
| [5] | Step size ratio (robot vs microgrid) | 0.0625 / 2.5e-5 = 2500 | **holds**, certified by Lean; the printed numbers give 2500 |
| [5] | Relative horizon length (robot vs microgrid) | 5 / 0.5 = 10 | **holds**, certified by Lean; the printed numbers give 10 |
| [8] | Error ratio (PINN vs hybrid) | 1e-3/1e-4 = 10 | **holds**, certified by Lean; the printed numbers give 10 |
| [11] | relative L2 error ratio vs GP-based PINN | 6.7e-4 / 6.7e-2 = 0.01 | **holds**, certified by Lean; the printed numbers give 1.00000e-2 |
| [12] | Training data ratio PIKAN/DNN | 10/100 = 0.1 | **holds**, certified by Lean; the printed numbers give 0.100000 |
| [20] | Euler points vs NN points ratio | 100*200/200 = 100 | **holds**, certified by Lean; the printed numbers give 100 |
| [20] | Energy error ratio (HH long time) | 0.5/1 = 0.5 | **holds**, certified by Lean; the printed numbers give 0.500000 |
| [22] | Energy discrepancy ratio LNN vs baseline | 0.4/8*100 = 5.0 | **holds**, certified by Lean; the printed numbers give 5 |
| [25] | total epochs for 5-model flow-over-mountain | 5*15000 = 75000 | **holds**, certified by Lean; the printed numbers give 75000 |
| [25] | total epochs for 6-model flow-over-mountain | 6*15000 = 90000 | **holds**, certified by Lean; the printed numbers give 90000 |
| [25] | total epochs for 5-model Rossby-Haurwitz | 40000+4*20000 = 120000 | **holds**, certified by Lean; the printed numbers give 120000 |
| [27] | 70x better accuracy, 700x less time | 700/70 = 10 | **holds**, certified by Lean; the printed numbers give 10 |
| [27] | orders of magnitude improvement in speed | 10^3 = 1000 | **holds**, certified by Lean; the printed numbers give 1000 |
| [28] | loss ratio (1000 epochs) | 1e-4/1e-3 = 0.1 | **holds**, certified by Lean; the printed numbers give 0.100000 |
| [30] | TAD ratio (CAE/PhyCAE test) | 1e-2/1e-5 = 1000 | **holds**, certified by Lean; the printed numbers give 1000 |
| [32] | RMSE improvement of PGNN over GLM on Mille Lacs | 1.69 - 0.73 = 0.96 | **holds**, certified by Lean; the printed numbers give 0.960000 |
| [34] | parameter reduction Helmholtz | (2751-771)/2751*100 = 72 | **holds**, certified by Lean; the printed numbers give 71.9738 |
| [34] | parameter reduction Cavity | (8003-923)/8003*100 = 88 | **holds**, certified by Lean; the printed numbers give 88.4668 |
| [34] | parameter reduction Wave | (2751-796)/2751*100 = 71.1 | **holds**, certified by Lean; the printed numbers give 71.0651 |
| [34] | parameter reduction Klein-Gordon | (2751-771)/2751*100 = 72 | **holds**, certified by Lean; the printed numbers give 71.9738 |
| [34] | parameter reduction convection-diffusion | (7901-821)/7901*100 = 89.6 | **holds**, certified by Lean; the printed numbers give 89.6089 |
| [34] | L2 error reduction convection-diffusion u | (12.62-4.54)/12.62*100 = 64 | **holds**, certified by Lean; the printed numbers give 64.0254 |
| [44] | Testing loss ratio (baseline vs K2) | 1e-2/1e-4 = 100 | **holds**, certified by Lean; the printed numbers give 100 |
| [44] | Constraint loss ratio (K3 vs K4) | 1e-1/1e-5 = 10000 | **holds**, certified by Lean; the printed numbers give 10000 |
| [44] | Rollout error improvement with K2 vs baseline | 1e-1/1e-2 = 10 | **holds**, certified by Lean; the printed numbers give 10 |
| [45] | L∞ error ratio SPINN 200 vs 300 (u) | 0.022839/0.012010 = 1.90 | **holds**, certified by Lean; the printed numbers give 1.90167 |

## 9. Limitations

- The study cites 61 papers: 60 read in full by software, and [61], added by hand and read in full by an AI assistant (Claude).
- Only openly readable texts were read. Work behind a paywall, or that these indexes do not have, is missing.
- The notes on the 60 papers were taken by a language model (Qwen3-Coder-Next), and its quotations were checked against the papers by software. Its first text had errors: it called PINNs an alternative to classical solvers that matches or exceeds them, mixed up reference numbers, misread some comparisons, and left 26 papers undiscussed. The title, abstract, introduction, analysis, recommendations and conclusion were rewritten by another AI assistant (Claude), which looked up the figures used in the text in the papers. No person has checked the report.
- A figure is taken into the lists of results only where the paper's text has it, with the quoted words, and its conditions as far as the text beside it gives them. Which condition belongs to which figure is still the model's reading.
- The comparisons with other methods could not be taken from 5 of the papers read in full, as the language model, or the filter of its server, gave no answer; what is said of them was not held against their tables: NeuralFoil: An Airfoil Aerodynamics Analysis Tool Using Physics-Informed Machine Learning; Adaptive Training of Grid-Dependent Physics-Informed Kolmogorov-Arnold Networks; Controlled oscillation modeling using port-Hamiltonian neural networks; WINO: A weak-form physics informed neural operator for hyperelasticity on variable domains; Stochastic Port-Hamiltonian Neural Networks: Universal Approximation with Passivity Guarantees.
- Results of different papers were obtained under different conditions; figures set side by side are not a benchmark.
- Collecting ended at the request's limit of 7000 records; there may be more.
- The references of 16 of the best papers were looked up in Semantic Scholar; 352 papers were found only there.
- Of the papers with the same grade, those read in full were taken in turn from equal parts of the period, the most cited of each part first, by the counts the indexes give. Which of them were read is so a matter of this rule, not only of their worth.
- Up to a quarter of the places for reading went first to papers that two or more of the best papers found cite, whatever their grade above "off the topic".
- The model graded 3579 records against the request and found 264 off the topic (on_topic in the records); they are listed last and left out of the summary.
- 3957 records were matched by the request's words only, not by the model.


## 10. Conclusion

Physics in the loss and physics in the structure solve different problems. A penalty is easy to add and handles known equations with missing pieces, but it promises nothing: the result is as good as the training, and for ordinary forward problems classical solvers remain faster and more accurate where the papers measured both. Structure gives real guarantees for any weights, but they concern the learned model, not its agreement with the world, and they are lost with an unsuitable time integrator.

Hamiltonian networks are right for systems without friction and with known momenta, which are few in engineering. Port-Hamiltonian networks remove both the friction and the input restriction and are the better investment, above all for control and for systems built from parts. Their weak side is evidence: mostly small and simulated systems, and mixed results on real data. The sensible next step is not a larger network but a fair test: one real machine, a grey-box and a black-box rival, few data, and a check outside the training range.

## References

[1] Sifan Wang, Yujun Teng, Paris G. Perdikaris. Understanding and Mitigating Gradient Flow Pathologies in Physics-Informed Neural Networks. SIAM Journal on Scientific Computing, 2021. <https://doi.org/10.1137/20m1318043> *Read in full.*

[2] Himanshu Pandey, Anshima Singh, Ratikanta Behera. An efficient wavelet-based physics-informed neural network for multiscale problems. Neural Networks, 2026. <https://doi.org/10.1016/j.neunet.2026.108860> *Read in full.*

[3] Tim De Ryck, Siddhartha Mishra. Numerical analysis of physics-informed neural networks and related models in physics-informed machine learning. Acta Numerica, 2024. <https://doi.org/10.1017/s0962492923000089> *Read in full.*

[4] Aditi S. Krishnapriyan, Amir Gholami, Shandian Zhe, Robert Michael Kirby, Michael W. Mahoney. Characterizing possible failure modes in physics-informed neural networks. neural information processing systems, 2021. <https://doi.org/10.48550/arxiv.2109.01050> *Read in full.*

[5] Muhammad Zakwan, Giancarlo Ferrari-Trecate. Neural Port-Hamiltonian Models for Nonlinear Distributed Control: An Unconstrained Parameterization Approach. IEEE Transactions on Automatic Control, 2026. <https://doi.org/10.1109/tac.2026.3683628> *Read in full.*

[6] Soumya Singh, Yvonne Eboumbou Ebongue, Shahed Rezaei, Kai Peter Birke. Hybrid Modeling of Lithium-Ion Battery: Physics-Informed Neural Network for Battery State Estimation. Batteries, 2023. <https://doi.org/10.3390/batteries9060301> *Read in full.*

[7] E. Samaniego, C. Anitescu, S. Goswami, Vien Minh Nguyen-Thanh, Hong-Wei Guo, Khader M. Hamdia, et al.. An Energy Approach to the Solution of Partial Differential Equations in Computational Mechanics via Machine Learning: Concepts, Implementation and Applications. Computer Methods in Applied Mechanics and Engineering, 2019. <https://doi.org/10.1016/j.cma.2019.112790> *Read in full.*

[8] S. Markidis. The Old and the New: Can Physics-Informed Deep-Learning Replace Traditional Linear Solvers?. Frontiers in Big Data, 2021. <https://doi.org/10.3389/fdata.2021.669097> *Read in full.*

[9] Peter D. Sharpe, Robert John Hansman Jr.. NeuralFoil: An Airfoil Aerodynamics Analysis Tool Using Physics-Informed Machine Learning. arXiv, 2025. <https://doi.org/10.48550/arxiv.2503.16323> *Read in full.*

[10] Tim De Ryck, Siddhartha Mishra, Roberto Molinaro. wPINNs: Weak Physics Informed Neural Networks for Approximating Entropy Solutions of Hyperbolic Conservation Laws. SIAM Journal on Numerical Analysis, 2024. <https://doi.org/10.1137/22m1522504> *Read in full.*

[11] M. Raissi, P. Perdikaris, G. Karniadakis. Physics Informed Deep Learning (Part I): Data-driven Solutions of Nonlinear Partial Differential Equations. arXiv.org, 2017. <https://arxiv.org/abs/1711.10561> *Read in full.*

[12] Hang Shuai, F. Li. Physics-Informed Kolmogorov-Arnold Networks for Power System Dynamics. IEEE Open Access Journal of Power and Energy, 2024. <https://doi.org/10.1109/oajpe.2025.3529928> *Read in full.*

[13] Kaan Sel, Amirmohammad Mohammadi, R. Pettigrew, R. Jafari. Physics-informed neural networks for modeling physiological time series for cuffless blood pressure estimation. npj Digit. Medicine, 2023. <https://doi.org/10.1038/s41746-023-00853-4> *Read in full.*

[14] Xiaotian Jiang, Danshi Wang, Qirui Fan, Min Zhang, Chao Lü, Alan Pak Tao Lau. Physics‐Informed Neural Network for Nonlinear Dynamics in Fiber Optics. Laser & Photonics Review, 2022. <https://doi.org/10.1002/lpor.202100483> *Read in full.*

[15] Qizhi He, Alexandre M. Tartakovsky. Physics‐Informed Neural Network Method for Forward and Backward Advection‐Dispersion Equations. Water Resources Research, 2021. <https://doi.org/10.1029/2020wr029479> *Read in full.*

[16] Heechang Kim, Qianying Cao, Hyomin Shin, Seungchul Lee, George Em Karniadakis, Minseok Choi. Physics-informed laplace neural operator for solving partial differential equations. Journal of Computational Physics, 2026. <https://doi.org/10.1016/j.jcp.2026.115291> *Read in full.*

[17] Bruno Jacob, Amanda A. Howard, Panos Stinis. SPIKANs: separable physics-informed Kolmogorov–Arnold networks. Machine Learning: Science and Technology, 2025. <https://doi.org/10.1088/2632-2153/ae05af> *Read in full.*

[18] Elsa Dos Santos Cardoso‐Bihlo, Alexander Bihlo. Exactly conservative physics-informed neural networks and deep operator networks for dynamical systems. Neural Networks, 2024. <https://doi.org/10.1016/j.neunet.2024.106826> *Read in full.*

[19] Clara Lucía Galimberti, Luca Furieri, Liang Jie Xu, Giancarlo Ferrari-Trecate. Hamiltonian Deep Neural Networks Guaranteeing Nonvanishing Gradients by Design. IEEE Transactions on Automatic Control, 2023. <https://doi.org/10.1109/tac.2023.3239430> *Read in full.*

[20] Marios Mattheakis, David Sondak, Akshunna Shaurya Dogra, Pavlos Protopapas. Hamiltonian neural networks for solving equations of motion. Physical review. E, 2022. <https://doi.org/10.1103/physreve.105.065305> *Read in full.*

[21] Shaan A. Desai, Marios Mattheakis, David Sondak, Pavlos Protopapas, Stephen Roberts. Port-Hamiltonian neural networks for learning explicit time-dependent dynamical systems. Physical review. E, 2021. <https://doi.org/10.1103/physreve.104.034312> *Read in full.*

[22] Miles Cranmer, Sam Greydanus, Stephan Hoyer, Peter Battaglia, David Spergel, Shirley Ho. Lagrangian Neural Networks. arXiv, 2020. <https://doi.org/10.48550/arxiv.2003.04630> *Read in full.*

[23] Sifan Wang, Shyam Sankaran, Xiantao Fan, Panos Stinis, Paris G. Perdikaris. Simulating Three-dimensional Turbulence with Physics-informed Neural Networks. arXiv, 2025. <https://doi.org/10.48550/arxiv.2507.08972> *Read in full.*

[24] Thomas L. Beckers, Jacob H. Seidman, Paris G. Perdikaris, George J. Pappas. Gaussian Process Port-Hamiltonian Systems: Bayesian Learning with Physics Prior. IEEE Conference on Decision and Control (CDC), 2022. <https://doi.org/10.1109/cdc51059.2022.9992733> *Read in full.*

[25] Alexander Bihlo, Roman O. Popovych. Physics-informed neural networks for the shallow-water equations on the sphere. Journal of Computational Physics, 2022. <https://doi.org/10.1016/j.jcp.2022.111024> *Read in full.*

[26] Apostolos F. Psaros, Kenji Kawaguchi, G. Karniadakis. Meta-learning PINN loss functions. Journal of Computational Physics, 2021. <https://doi.org/10.1016/j.jcp.2022.111121> *Read in full.*

[27] Jian Cheng Wong, Abhishek Gupta, Chin Chun Ooi, Pao‐Hsiung Chiu, Jiao Liu, Yew-Soon Ong. Evolutionary Optimization of Physics-Informed Neural Networks: Evo-PINN Frontiers and Opportunities. IEEE Computational Intelligence Magazine, 2026. <https://doi.org/10.1109/mci.2025.3607749> *Read in full.*

[28] Yinping Li, Li Liu. Physics-Informed Neural Network-Based Nonlinear Model Predictive Control for Automated Guided Vehicle Trajectory Tracking. World Electric Vehicle Journal, 2024. <https://doi.org/10.3390/wevj15100460> *Read in full.*

[29] Spyros Rigas, Michalis Papachristou, Theofilos Papadopoulos, Fotios K. Anagnostopoulos, Georgios Alexandridis. Adaptive Training of Grid-Dependent Physics-Informed Kolmogorov-Arnold Networks. IEEE Access, 2024. <https://doi.org/10.1109/access.2024.3504962> *Read in full.*

[30] A. Mohan, N. Lubbers, M. Chertkov, D. Livescu. Embedding hard physical constraints in neural network coarse-graining of three-dimensional turbulence. Physical Review Fluids, 2023. <https://doi.org/10.1103/physrevfluids.8.014604> *Read in full.*

[31] Kirill Zubov, Zoe McCarthy, Yingbo Ma, Francesco Calisto, Valerio Pagliarino, Simone Azeglio, et al.. NeuralPDE: Automating Physics-Informed Neural Networks (PINNs) with Error Approximations. arXiv, 2021. <https://doi.org/10.48550/arxiv.2107.09443> *Read in full.*

[32] A. Daw, A. Karpatne, W. Watkins, J. Read, Vipin Kumar. Physics-guided Neural Networks (PGNN): An Application in Lake Temperature Modeling. arXiv.org, 2017. <https://arxiv.org/abs/1710.11431> *Read in full.*

[33] Maximino Linares, Guillaume Doras, Thomas Hélie, Axel Röebel. Controlled oscillation modeling using port-Hamiltonian neural networks. Physica D: Nonlinear Phenomena, 2026. <https://doi.org/10.1016/j.physd.2026.135341> *Read in full.*

[34] Afrah Farea, Saiful Khan, Mustafa Serdar Celebi. QCPINN: quantum-classical physics-informed neural networks for solving PDEs. Machine Learning: Science and Technology, 2025. <https://doi.org/10.1088/2632-2153/ae1c91> *Read in full.*

[35] Marco David, Florian Méhats. Symplectic learning for Hamiltonian neural networks. Journal of Computational Physics, 2023. <https://doi.org/10.1016/j.jcp.2023.112495> *Read in full.*

[36] Sølve Eidnes, Alexander Johannes Stasik, Camilla Sterud, Eivind Bøhn, Signe Riemer–Sørensen. Pseudo-Hamiltonian neural networks with state-dependent external forces. Physica D: Nonlinear Phenomena, 2023. <https://doi.org/10.1016/j.physd.2023.133673> *Read in full.*

[37] Achraf El Messaoudi, Karim Cherifi, Yann Le Gorrec, Yongxin Wu. PH-KAN: Port-Hamiltonian Kolmogorov-Arnold Network. arXiv, 2026. <https://doi.org/10.48550/arxiv.2606.14708> *Read in full.*

[38] J. de Curtò, I. de Zarzà. Hybrid State Estimation: Integrating Physics-Informed Neural Networks with Adaptive UKF for Dynamic Systems. Electronics, 2024. <https://doi.org/10.3390/electronics13112208> *Read in full.*

[39] Zhen Zhang, Zongren Zou, E. Kuhl, G. Karniadakis. Discovering a reaction-diffusion model for Alzheimer's disease by combining PINNs with symbolic regression. Computer Methods in Applied Mechanics and Engineering, 2023. <https://arxiv.org/abs/2307.08107> *Read in full.*

[40] Shamsulhaq Basir, Inanc Senocak. Physics and equality constrained artificial neural networks: Application to forward and inverse problems with multi-fidelity data fusion. Journal of Computational Physics, 2022. <https://doi.org/10.1016/j.jcp.2022.111301> *Read in full.*

[41] Li Wang, Zhen-Ya Yan. Data-driven rogue waves and parameter discovery in the defocusing NLS equation with a potential using the PINN deep learning. Physics Letters, 2020. <https://doi.org/10.1016/j.physleta.2021.127408> *Read in full.*

[42] Bokai Zhu, Yizheng Wang, Qinghui Zhang, Timon Rabczuk. WINO: A weak-form physics informed neural operator for hyperelasticity on variable domains. Computer Methods in Applied Mechanics and Engineering, 2026. <https://doi.org/10.1016/j.cma.2026.119356> *Read in full.*

[43] Juncai Pu, Yong Chen. Lax pairs informed neural networks solving integrable systems. Journal of Computational Physics, 2024. <https://doi.org/10.1016/j.jcp.2024.113090> *Read in full.*

[44] Franck Djeumou, Cyrus Neary, Éric Goubault, Sylvie Putot, Ufuk Topcu. Neural Networks with Physics-Informed Architectures and Constraints for Dynamical Systems Modeling. Learning for Dynamics and Control, 2022. <https://doi.org/10.48550/arxiv.2109.06407> *Read in full.*

[45] A. A. Ramabathiran, P. Ramachandran. SPINN: Sparse, Physics-based, and partially Interpretable Neural Networks for PDEs. Journal of Computational Physics, 2021. <https://doi.org/10.1016/j.jcp.2021.110600> *Read in full.*

[46] Michael Lutter, C. Ritter, Jan Peters. Deep Lagrangian Networks: Using Physics as Model Prior for Deep Learning. International Conference on Learning Representations, 2019. <https://arxiv.org/abs/1907.04490> *Read in full.*

[47] Fabian J. Roth, Dominik K. Klein, Maximilian Kannapinn, Jan Peters, Oliver Weeger. Stable Port-Hamiltonian Neural Networks. neural information processing systems, 2025. <https://doi.org/10.52202/085713-1693> *Read in full.*

[48] Binghang Lu, Christian Moya, Guang Lin. NSGA-PINN: A Multi-Objective Optimization Method for Physics-Informed Neural Network Training. Algorithms, 2023. <https://doi.org/10.3390/a16040194> *Read in full.*

[49] Thai Duong, Nikolay A. Atanasov. Hamiltonian-based Neural ODE Networks on the SE(3) Manifold For Dynamics Learning and Control. Robotics: Science and Systems, 2021. <https://doi.org/10.15607/rss.2021.xvii.086> *Read in full.*

[50] Q. C. Dong, Zi-Xuan Su, Qing Huo Liu, Wen Chen, Zhizhang, Chen. Physics-Informed Neural Operator for Electromagnetic Inverse Scattering Problems. arXiv, 2026. <https://doi.org/10.48550/arxiv.2603.25404> *Read in full.*

[51] Salah A. Faroughi, Farinaz Mostajeran. Neural Tangent Kernel Analysis to Probe Convergence in Physics-informed Neural Solvers: PIKANs vs. PINNs. Computers & Mathematics with Applications, 2025. <https://doi.org/10.1016/j.camwa.2026.05.003> *Read in full.*

[52] Wei Hong Zhou, Yongfu Xu. Data-Guided Physics-Informed Neural Networks for Solving Inverse Problems in Partial Differential Equations. arXiv, 2024. <https://doi.org/10.48550/arxiv.2407.10836> *Read in full.*

[53] Georgios Kissas, Yibo Yang, Eileen Hwuang, Walter R. Witschey, John A. Detre, Paris Perdikaris. Machine learning in cardiovascular flows modeling: Predicting arterial blood pressure from non-invasive 4D flow MRI data using physics-informed neural networks. Published on Computer Methods in Applied Mechanics and Engineering 2019, 2019. <https://doi.org/10.1016/j.cma.2019.112623> *Read in full.*

[54] Luca Di Persio, Matthias Ehrhardt, Youness Outaleb. Stochastic Port-Hamiltonian Neural Networks: Universal Approximation with Passivity Guarantees. arXiv, 2026. <https://doi.org/10.48550/arxiv.2603.10078> *Read in full.*

[55] Simon Heilig, Alessio Gravina, Alessandro Trenta, Claudio Gallicchio, Davide Bacciu. Port-Hamiltonian Architectural Bias for Long-Range Propagation in Deep Graph Networks. International Conference on Learning Representations, 2025. <https://doi.org/10.48550/arxiv.2405.17163> *Read in full.*

[56] Sarvin Moradi, Gerben Izaak Beintema, Nick O. Jaensson, Roland Tóth, Maarten Schoukens. Port-Hamiltonian neural networks with output error noise models. Automatica, 2026. <https://doi.org/10.1016/j.automatica.2026.112892> *Read in full.*

[57] Matteo Calafà, Emil Hovad, Allan Peter Engsig‐Karup, Tito Andriollo. Physics-Informed Holomorphic Neural Networks (PIHNNs): Solving 2D linear elasticity problems. Computer Methods in Applied Mechanics and Engineering, 2024. <https://doi.org/10.1016/j.cma.2024.117406> *Read in full.*

[58] C. So, Pang-Yung Siu. Higher-order-ReLU-KANs (HRKANs) for Solving Physics-informed Neural Networks (PINNs) More Accurately, Robustly and Faster. 2025 IEEE World AI IoT Congress (AIIoT), 2024. <https://doi.org/10.1109/aiiot65859.2025.11105234> *Read in full.*

[59] Levi D. McClenny, Ulisses M. Braga-Neto. Self-Adaptive Physics-Informed Neural Networks. Journal of Computational Physics, 2022. <https://doi.org/10.1016/j.jcp.2022.111722> *Read in full.*

[60] Ameya D. Jagtap, Kenji Kawaguchi, George Em Karniadakis. Adaptive activation functions accelerate convergence in deep and physics-informed neural networks. Journal of Computational Physics, 2019. <https://doi.org/10.1016/j.jcp.2019.109136> *Read in full.*

[61] Samuel Greydanus, Misko Dzamba, Jason Yosinski. Hamiltonian Neural Networks. Advances in Neural Information Processing Systems, 2019. <https://arxiv.org/abs/1906.01563> *Added by hand; read in full by Claude.*

## Appendix

This paper is also in paper.pdf and paper.tex.

All the records are in records.csv.

## Figures

| Field | Records that have it | Share |
|---|---:|---:|
| title | 7536 | 100% |
| date | 7536 | 100% |
| url | 7536 | 100% |
| authors | 7389 | 98% |
| abstract | 6135 | 81% |
| open_access | 5761 | 76% |
| doi | 5052 | 67% |
| cited_by | 5047 | 67% |
| venue | 4711 | 63% |
| arxiv_id | 3931 | 52% |
| pdf_url | 2599 | 34% |
| excluded | 264 | 4% |
| published_abstract | 50 | 1% |

**Match with the request:** 90 to 100 (2709), 60 to 89 (2611), 30 to 59 (1901), below 30 (315)

**Adequacy (complete, confirmed):** 90 to 100 (1037), 60 to 89 (4023), 30 to 59 (2465), below 30 (11)

**Records per source:** openalex (3232), arxiv (3142), crossref (1782), semanticscholar (751), fulltext (60)

**By month:** 2026-12 (247), 2026-11 (273), 2026-10 (279), 2026-09 (299), 2026-08 (235), 2026-07 (250), 2026-06 (248), 2026-05 (242), 2026-04 (216), 2026-03 (235), 2026-02 (174), 2026-01 (258)

**Most frequent venues:** arXiv (487), Journal of Computational Physics (135), Computer Methods in Applied Mechanics and Engineering (110), Zenodo (CERN European Organization for Nuclear Research) (97), SSRN Electronic Journal (70), International Journal of Neural Network (55), IEEE Access (50), International Conference on Machine Learning (45), neural information processing systems (44), arXiv.org (40), Neural Networks (37), International Conference on Learning Representations (34)

## How it was collected

Parameters: `{"allow":[],"catalog":true,"compare":false,"deny":[],"enrich":true,"fields":[],"from":"2017-01-01","instructions":"Treat physics-informed neural networks (PINNs) as the general field, and Hamiltonian neural networks (HNNs) and port-Hamiltonian neural networks (PHNNs) as its special case, with a theme of its own at least as deep as the rest. Explain how they relate: physics as a soft penalty in the loss (PINN) against physics built into the structure (HNN: conserved energy; port-Hamiltonian: energy, dissipation, inputs and interconnection). Compare the approaches by how the physics enters (loss, architecture, integrator), by which systems they fit (conservative, dissipative, driven, coupled, ODE, PDE, DAE), by what is guaranteed (energy conservation, passivity, stability) and whether it is proved or only observed, by accuracy against classical numerical solvers and against plain neural networks or neural ODEs, by long-horizon error and energy drift, by noise and amount of data, by training and inference cost, and by whether code is public. Say for each gain what it was measured against, and whether the classical solver was compared at equal accuracy. Report failures as carefully as gains: stiff or multi-scale problems, spectral bias, unbalanced losses, weak baselines, need of canonical coordinates or of derivatives, toy systems only. Treat control, system identification and composition of learned subsystems by ports. The reader wants to decide what to develop: analyse the domain, the directions for future development, the perspectives, what is not yet shown, and what can be implemented now with open software and a single GPU server.","kind":"papers","language":"English","level":"study","max_records":7000,"max_requests":1500,"max_units":60,"pages":2,"parallel":3,"queries":["Hamiltonian neural network","port-Hamiltonian neural network","port-Hamiltonian AND machine learning","port-Hamiltonian AND neural ODE","dissipative Hamiltonian AND neural network","symplectic neural network","Lagrangian neural network","structure-preserving AND neural network","energy-based control AND neural network","physics-informed neural networks","physics-informed AND training failure","physics-informed AND loss balancing","physics-informed AND domain decomposition","physics-informed AND inverse problem","physics-informed neural operator","physics-informed AND error analysis","physics-informed AND uncertainty quantification","physics-informed AND control","physics-informed AND system identification","physics-informed AND benchmark"],"read":60,"sort":"match","sources":["arxiv","openalex","crossref"],"verify":true}`

| Source | Enquiry | Requests | New records | Failed | Refused by the rules | Not asked | Why |
|---|---|---:|---:|---:|---:|---:|---|
| openalex | physics-informed AND uncertainty quantification | 2 | 174 | 0 | 0 | 0 |  |
| openalex | port-Hamiltonian neural network | 2 | 112 | 0 | 0 | 0 |  |
| openalex | physics-informed AND loss balancing | 2 | 169 | 0 | 0 | 0 |  |
| arxiv | physics-informed AND training failure | 1 | 8 | 0 | 0 | 0 |  |
| fulltext | 6 papers in full, round 2 | 8 | 0 | 3 | 0 | 0 | no_notes model_failed ×1, no_notes not_borne_out ×2 |
| openalex | physics-informed AND domain decomposition | 2 | 170 | 0 | 0 | 0 |  |
| arxiv | Hamiltonian neural network | 1 | 23 | 0 | 0 | 0 |  |
| fulltext | 4 papers in full, round 4 | 5 | 0 | 1 | 0 | 0 | http 404 ×1 |
| crossref | physics-informed neural operator | 10 | 231 | 0 | 0 | 0 | retried http 429 ×4 (not finished) |
| openalex | energy-based control AND neural network | 2 | 167 | 0 | 0 | 0 |  |
| versions | published versions of 23 preprints, round 2 | 30 | 0 | 12 | 0 | 0 | http 404 ×6, no_abstract ×6 |
| arxiv | physics-informed AND domain decomposition | 2 | 64 | 0 | 0 | 0 |  |
| crossref | physics-informed AND uncertainty quantification | 8 | 25 | 0 | 0 | 0 | retried http 429 ×5 |
| crossref | port-Hamiltonian AND neural ODE | 4 | 0 | 0 | 0 | 0 | retried http 429 ×3 |
| openalex | physics-informed neural operator | 2 | 190 | 0 | 0 | 0 |  |
| crossref | physics-informed AND domain decomposition | 3 | 9 | 0 | 0 | 0 | retried http 429 ×1 |
| fulltext | 6 papers in full, round 1 | 9 | 0 | 6 | 0 | 0 | no_notes model_failed ×3, no_notes not_borne_out ×1, robots_disallow ×2 |
| fulltext | 6 papers in full, round 2 | 8 | 0 | 3 | 0 | 0 | no_full_text ×1, no_notes not_borne_out ×2 |
| crossref | port-Hamiltonian neural network | 10 | 48 | 0 | 0 | 0 | retried http 429 ×6 (not finished) |
| openalex | port-Hamiltonian AND machine learning | 2 | 110 | 0 | 0 | 0 |  |
| openalex | physics-informed AND training failure | 2 | 168 | 0 | 0 | 0 |  |
| arxiv | physics-informed neural networks | 11 | 498 | 0 | 0 | 0 | retried http 429 ×1 (not finished) |
| openalex | physics-informed AND error analysis | 2 | 138 | 0 | 0 | 0 |  |
| openalex | Hamiltonian neural network | 2 | 96 | 0 | 0 | 0 |  |
| arxiv | structure-preserving AND neural network | 2 | 136 | 0 | 0 | 0 |  |
| openalex | physics-informed neural networks | 2 | 159 | 0 | 0 | 0 |  |
| crossref | Lagrangian neural network | 10 | 73 | 1 | 0 | 0 | http 429 ×1, retried http 429 ×6 |
| given | what 16 of the best papers cite | 18 | 536 | 0 | 0 | 0 | retried http 429 ×2 |
| fulltext | 6 papers in full, round 1 | 10 | 0 | 9 | 0 | 0 | http 403 ×2, no_full_text ×2, no_notes model_failed ×1, no_notes not_borne_out ×4 |
| fulltext | 6 papers in full, round 2 | 7 | 0 | 2 | 0 | 0 | http 404 ×1, robots_disallow ×1 |
| crossref | physics-informed AND system identification | 4 | 0 | 1 | 0 | 0 | http 429 ×1, retried http 429 ×3 |
| arxiv | port-Hamiltonian AND machine learning | 1 | 5 | 0 | 0 | 0 |  |
| crossref | physics-informed AND loss balancing | 1 | 0 | 0 | 0 | 0 |  |
| openalex | dissipative Hamiltonian AND neural network | 2 | 167 | 0 | 0 | 0 |  |
| arxiv | physics-informed AND uncertainty quantification | 3 | 147 | 0 | 0 | 0 |  |
| versions | published versions of 4 preprints, round 3 | 4 | 0 | 0 | 0 | 0 |  |
| crossref | symplectic neural network | 10 | 339 | 0 | 0 | 0 | retried http 429 ×4 (not finished) |
| arxiv | physics-informed AND benchmark | 13 | 763 | 0 | 0 | 0 | retried http 429 ×2 |
| arxiv | physics-informed AND loss balancing | 1 | 8 | 0 | 0 | 0 |  |
| arxiv | energy-based control AND neural network | 1 | 3 | 0 | 0 | 0 |  |
| fulltext | 6 papers in full, round 2 | 9 | 0 | 6 | 0 | 0 | http 404 ×1, no_full_text ×1, no_notes model_failed ×1, no_notes not_borne_out ×3 |
| openalex | physics-informed AND system identification | 2 | 193 | 0 | 0 | 0 |  |
| crossref | physics-informed AND control | 9 | 274 | 0 | 0 | 0 | retried http 429 ×1 |
| openalex | port-Hamiltonian AND neural ODE | 2 | 174 | 0 | 0 | 0 |  |
| crossref | physics-informed neural networks | 5 | 73 | 1 | 0 | 0 | http 429 ×1, retried http 429 ×3 |
| fulltext | 6 papers in full, round 1 | 8 | 0 | 4 | 0 | 0 | no_notes model_failed ×2, no_notes not_borne_out ×1, robots_disallow ×1 |
| arxiv | physics-informed AND error analysis | 1 | 20 | 0 | 0 | 0 |  |
| arxiv | port-Hamiltonian neural network | 1 | 0 | 0 | 0 | 0 |  |
| openalex | structure-preserving AND neural network | 2 | 172 | 0 | 0 | 0 |  |
| arxiv | physics-informed AND system identification | 1 | 23 | 0 | 0 | 0 |  |
| crossref | physics-informed AND inverse problem | 7 | 62 | 0 | 0 | 0 | retried http 429 ×3 |
| arxiv | symplectic neural network | 1 | 1 | 0 | 0 | 0 |  |
| fulltext | 6 papers in full, round 2 | 7 | 0 | 1 | 0 | 0 | no_notes model_failed ×1 |
| crossref | Hamiltonian neural network | 6 | 40 | 1 | 0 | 0 | http 429 ×1, retried http 429 ×4 |
| crossref | structure-preserving AND neural network | 1 | 10 | 0 | 0 | 0 |  |
| crossref | physics-informed AND error analysis | 1 | 13 | 0 | 0 | 0 |  |
| fulltext | 6 papers in full, round 2 | 7 | 0 | 2 | 0 | 0 | no_notes model_failed ×1, robots_disallow ×1 |
| crossref | energy-based control AND neural network | 7 | 87 | 1 | 0 | 0 | http 429 ×1, retried http 429 ×5 |
| fulltext | 7 papers in full, round 1 | 12 | 0 | 9 | 0 | 0 | no_notes model_failed ×6, no_notes not_borne_out ×2, robots_disallow ×1 |
| openalex | Lagrangian neural network | 2 | 140 | 0 | 0 | 0 |  |
| crossref | physics-informed AND training failure | 2 | 0 | 0 | 0 | 0 | retried http 429 ×1 |
| fulltext | 7 papers in full, round 1 | 9 | 0 | 7 | 0 | 0 | body_too_large ×1, no_full_text ×1, no_notes model_failed ×2, no_notes not_borne_out ×2, robots_disallow ×1 |
| openalex | physics-informed AND benchmark | 2 | 145 | 0 | 0 | 0 |  |
| arxiv | physics-informed neural operator | 3 | 29 | 0 | 0 | 0 | retried timeout ×1 |
| openalex | physics-informed AND inverse problem | 2 | 154 | 0 | 0 | 0 |  |
| fulltext | 7 papers in full, round 3 | 13 | 0 | 7 | 0 | 0 | http 503 ×1, no_notes not_borne_out ×5, retried http 503 ×3, robots_disallow ×1 |
| versions | published versions of 30 preprints, round 1 | 34 | 0 | 6 | 0 | 0 | http 404 ×2, no_abstract ×4 |
| fulltext | 7 papers in full, round 1 | 18 | 0 | 13 | 0 | 0 | http 503 ×1, no_notes model_failed ×4, no_notes not_borne_out ×7, retried http 503 ×3, robots_disallow ×1 |
| arxiv | physics-informed AND control | 9 | 500 | 0 | 0 | 0 | retried http 429 ×1 (not finished) |
| arxiv | physics-informed AND inverse problem | 9 | 333 | 0 | 0 | 0 | retried http 429 ×3 (not finished) |
| fulltext | 7 papers in full, round 1 | 16 | 0 | 10 | 0 | 0 | http 503 ×1, no_notes model_failed ×3, no_notes not_borne_out ×5, retried http 503 ×3, robots_disallow ×1 |
| crossref | dissipative Hamiltonian AND neural network | 1 | 0 | 0 | 0 | 0 |  |
| arxiv | dissipative Hamiltonian AND neural network | 1 | 1 | 0 | 0 | 0 |  |
| openalex | symplectic neural network | 2 | 174 | 0 | 0 | 0 |  |
| arxiv | Lagrangian neural network | 1 | 31 | 0 | 0 | 0 |  |
| openalex | physics-informed AND control | 2 | 121 | 0 | 0 | 0 |  |
| arxiv | port-Hamiltonian AND neural ODE | 1 | 1 | 0 | 0 | 0 |  |
| crossref | port-Hamiltonian AND machine learning | 4 | 0 | 0 | 0 | 0 | retried http 429 ×3 |
| crossref | physics-informed AND benchmark | 4 | 32 | 0 | 0 | 0 | retried http 429 ×2 |
| fulltext | 7 papers in full, round 1 | 9 | 0 | 6 | 0 | 0 | no_notes model_failed ×1, no_notes not_borne_out ×3, robots_disallow ×2 |
| fulltext | 7 papers in full, round 1 | 15 | 0 | 9 | 0 | 0 | http 404 ×1, http 503 ×1, no_notes model_failed ×4, retried http 503 ×3, robots_disallow ×3 |

- Collecting ended at the request's limit of 7000 records; there may be more.
- The references of 16 of the best papers were looked up in Semantic Scholar; 352 papers were found only there.
- Of the papers with the same grade, those read in full were taken in turn from equal parts of the period, the most cited of each part first, by the counts the indexes give. Which of them were read is so a matter of this rule, not only of their worth.
- Up to a quarter of the places for reading went first to papers that two or more of the best papers found cite, whatever their grade above "off the topic".
- The model graded 3579 records against the request and found 264 off the topic (on_topic in the records); they are listed last and left out of the summary.
- 3957 records were matched by the request's words only, not by the model.

## Sources and licences

- Thank you to arXiv for use of its open access interoperability.
- Metadata from OpenAlex (CC0).
- Metadata from Crossref.

import Foundation

/// Math command names the typo rule matches against (`Repair.nearestCommand`), by the package
/// that defines them ("latex": always there). Names only, without the backslash. A package
/// Hbar does not load is here too: its names are no typos (\href is not \ref).
enum Commands {
    static let byPackage: [String: [String]] = [
        "latex": """
        acute aleph alpha amalg angle approx arccos arcsin arctan arg ast asymp backslash bar begin
        beta bf Big big bigcap bigcup Bigg bigg Biggl biggl Biggr biggr Bigl bigl bigodot bigoplus
        bigotimes Bigr bigr bigsqcup bigtriangledown bigtriangleup biguplus bigvee bigwedge bot
        bowtie breve bullet cap cdot cdots check chi circ colon cong coprod cos cosh cot coth csc
        cup dagger dashv ddagger ddot ddots deg Delta delta det diamond dim displaystyle div dot
        doteq dots Downarrow downarrow ell emph emptyset end epsilon equiv eta exists exp forall
        frac frown Gamma gamma gcd ge geq gets gg grave hat hbar hom hookleftarrow hookrightarrow
        hphantom hspace iff Im in inf infty int iota it kappa ker label Lambda lambda langle lbrace
        lceil ldots le left Leftarrow leftarrow leftharpoonup Leftrightarrow leftrightarrow leq
        lfloor lg lim liminf limits limsup ll ln lnot log Longleftarrow longleftarrow
        Longleftrightarrow longleftrightarrow longmapsto Longrightarrow longrightarrow mapsto
        mathbf mathcal mathit mathnormal mathrm mathsf mathtt max mid middle min models mp mu nabla
        ne nearrow neg neq ni nolimits notin nu nwarrow odot oint Omega omega ominus oplus oslash
        otimes overbrace overleftarrow overline overrightarrow overset parallel partial perp
        phantom Phi phi Pi pi pm Pr prec preceq prime prod propto Psi psi qquad quad rangle rbrace
        rceil Re ref rfloor rho right Rightarrow rightarrow rightharpoonup rm scriptscriptstyle
        scriptstyle searrow sec setminus Sigma sigma sim simeq sin sinh smile sqcap sqcup sqrt
        stackrel star subset subseteq succ succeq sum sup supset supseteq swarrow tan tanh tau text
        textbf textit textrm textsf textstyle texttt Theta theta tilde times to top triangle
        triangleleft triangleright underbrace underline underset Uparrow uparrow Updownarrow
        updownarrow uplus Upsilon upsilon varepsilon varphi varpi varrho varsigma vartheta vdash
        vdots vec vee Vert vert vphantom vspace wedge widehat widetilde wp wr Xi xi zeta
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "amsmath": """
        binom boldsymbol dbinom dfrac dotsb dotsc dotsi dotsm eqref idotsint iiint iint impliedby
        implies lVert lvert nonumber notag operatorname overleftrightarrow rVert rvert substack tag
        tbinom text tfrac underleftarrow underrightarrow xleftarrow xrightarrow
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "amssymb": """
        backepsilon because beth blacksquare blacktriangleleft blacktriangleright Box boxplus
        boxtimes checkmark circledast complement daleth digamma geqslant ggg gimel gtrsim hslash
        intercal leftleftarrows leqslant lesssim lll lozenge ltimes mathbb mathfrak nexists ngeq
        nleq nRightarrow nrightarrow nsubseteq rightrightarrows rightsquigarrow rtimes square
        subsetneq supsetneq therefore twoheadrightarrow varkappa varnothing
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "physics": """
        abs acomm admat anticommutator antidiagonalmatrix bmqty bra braket comm commutator cp cross
        curl dd diagonalmatrix div dmat dv dyad erf ev expval fdv flatfrac grad imat innerproduct
        ip ket ketbra laplacian matrixelement matrixquantity mel mqty norm op order outerproduct
        paulimatrix pb pdv pmat pmqty poissonbracket PV pv qall qand qas qassume qc qcc qelse qeven
        qfor qgiven qif qin qinteger qlet qodd qor qotherwise qq qsince qthen qty qunless qusing
        rank Res smqty Tr tr trace va var vb vdot vmqty vu xmat zmat
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "hyperref": """
        autoref href hyperlink hyperref hypertarget nameref nolinkurl phantomsection texorpdfstring
        url
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "siunitx": """
        ang num numrange qty qtyrange SI si tablenum unit
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "mhchem": """
        ce pu
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "bbm": """
        mathbbm mathbbmss mathbbmtt
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "dsfont": """
        mathds
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "mathrsfs": """
        mathscr
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "cleveref": """
        Cref cref crefrange labelcref
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "bm": """
        bm
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "mathtools": """
        Coloneqq coloneqq eqqcolon mathclap mathllap mathrlap overbracket prescript shortintertext
        underbracket xhookrightarrow xmapsto
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "cancel": """
        bcancel cancel cancelto xcancel
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "xcolor": """
        color colorbox definecolor fcolorbox textcolor
        """.split(whereSeparator: \.isWhitespace).map(String.init),
        "braket": """
        Bra bra Braket braket Ket ket Set set
        """.split(whereSeparator: \.isWhitespace).map(String.init),
    ]

    /// How often a physics article and a report use each (27 Dec corpus, names only): the
    /// rank among candidates as close (\quqad: \qquad, not \quad).
    static let usage: [String: Int] = [
        "vb": 163, "mu": 158, "sigma": 128, "text": 126, "nu": 112, "dagger": 106, "mathcal": 104,
        "rm": 83, "tilde": 65, "sum": 57, "Delta": 56, "alpha": 54, "label": 50, "bm": 43,
        "frac": 37, "omega": 36, "psi": 29, "ket": 28, "theta": 27, "pm": 25, "Gamma": 24,
        "gamma": 24, "bar": 21, "xi": 20, "Sigma": 19, "begin": 19, "downarrow": 19, "end": 19,
        "epsilon": 19, "langle": 18, "qty": 18, "rangle": 18, "uparrow": 18, "diamond": 17,
        "Big": 16, "qquad": 16, "Psi": 15, "mathbb": 15, "sqrt": 15, "in": 14, "tau": 14, "pi": 12,
        "left": 11, "right": 11, "delta": 9, "times": 8, "boldsymbol": 7, "sin": 6, "cos": 5,
        "dots": 5, "lambda": 5, "otimes": 5, "phi": 5, "underbrace": 5, "equiv": 4, "hat": 4,
        "implies": 4, "ldots": 4, "mathbf": 4, "rightarrow": 4, "approx": 3, "mathrm": 3,
        "beta": 2, "braket": 2, "cdot": 2, "ell": 2, "eqref": 2, "hspace": 2, "iff": 2, "mp": 2,
        "quad": 2, "sim": 2, "xrightarrow": 2, "cross": 1, "dv": 1, "ge": 1, "gg": 1, "hbar": 1,
        "infty": 1, "int": 1, "ll": 1, "neq": 1, "prod": 1, "simeq": 1, "to": 1,
    ]
}

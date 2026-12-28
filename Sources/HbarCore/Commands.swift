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
        "unicode-math": """
        accurrent acidfree acute acwcirclearrow acwgapcirclearrow acwleftarcarrow
        acwopencirclearrow acwoverarcarrow acwunderarcarrow adots aleph amalg angdnr angle angles
        angleubar Angstrom annuity APLboxquestion APLboxupcaret APLnotbackslash APLnotslash approx
        approxeq approxeqq approxident arabichad arabicmaj arceq assert ast asteq asteraccent
        astrosun asymp awint backcong backdprime backprime backsim backsimeq backslash backtrprime
        bagmember bar barcap barcup bardownharpoonleft bardownharpoonright barleftarrow
        barleftarrowrightarrowbar barleftharpoondown barleftharpoonup barovernorthwestarrow
        barrightarrowdiamond barrightharpoondown barrightharpoonup baruparrow barupharpoonleft
        barupharpoonright Barv barV barvee barwedge BbbA Bbba BbbB Bbbb BbbC Bbbc BbbD Bbbd BbbE
        Bbbe Bbbeight BbbF Bbbf Bbbfive Bbbfour BbbG Bbbg BbbGamma Bbbgamma BbbH Bbbh BbbI Bbbi
        BbbJ Bbbj BbbK Bbbk BbbL Bbbl BbbM Bbbm BbbN Bbbn Bbbnine BbbO Bbbo Bbbone BbbP Bbbp BbbPi
        Bbbpi BbbQ Bbbq BbbR Bbbr BbbS Bbbs Bbbseven Bbbsix Bbbsum BbbT Bbbt Bbbthree Bbbtwo BbbU
        Bbbu BbbV Bbbv BbbW Bbbw BbbX Bbbx BbbY Bbby BbbZ Bbbz Bbbzero bbrktbrk bdtriplevdash
        because benzenr beth between bigblacktriangledown bigblacktriangleup bigbot bigcap bigcup
        bigcupdot biginterleave bigodot bigoplus bigotimes bigslopedvee bigslopedwedge bigsqcap
        bigsqcup bigstar bigtalloblong bigtimes bigtop bigtriangledown bigtriangleleft
        bigtriangleup biguplus bigvee bigwedge bigwhitestar blackcircledownarrow
        blackcircledrightdot blackcircledtwodots blackcircleulquadwhite blackdiamonddownarrow
        blackhourglass blackinwhitediamond blackinwhitesquare blacklefthalfcircle blackpointerleft
        blackpointerright blackrighthalfcircle blacksmiley blacktriangle blacktriangledown
        blacktriangleleft blacktriangleright blanksymbol blkhorzoval blkvertoval blockfull
        blockhalfshaded blocklefthalf blocklowhalf blockqtrshaded blockrighthalf
        blockthreeqtrshaded blockuphalf bNot bot botsemicircle bowtie boxast boxbar boxbox
        boxbslash boxcircle boxdiag boxdot boxminus boxonbox boxplus boxtimes breve
        bsimilarleftarrow bsimilarrightarrow bsolhsub btimes bullseye Bumpeq bumpeq bumpeqq candra
        Cap cap capbarcup capdot capovercup capwedge caretinsert carriagereturn ccwundercurvearrow
        cdot cdotp check checkmark cirbot circeq circlebottomhalfblack circledast circledbullet
        circledcirc circleddash circledequal circledownarrow circledparallel circledrightdot
        circledstar circledtwodots circledvert circledwhitebullet circlehbar circlelefthalfblack
        circlellquad circlelrquad circleonleftarrow circleonrightarrow circlerighthalfblack
        circletophalfblack circleulquad circleurquad circleurquadblack circlevertfill cirE cirfnint
        cirmid cirscir closedvarcap closedvarcup closedvarcupsmashprod closure clubsuit Colon
        Coloneq coloneq commaminus complement concavediamond concavediamondtickleft
        concavediamondtickright cong congdot conictaper conjquant coprod csub csube csup csupe
        cuberoot Cup cup cupbarcap cupdot cupleftarrow cupovercap cupvee curlyeqprec curlyeqsucc
        curlyvee curlywedge curvearrowleft curvearrowleftplus curvearrowright curvearrowrightminus
        cwcirclearrow cwgapcirclearrow cwopencirclearrow cwrightarcarrow cwundercurvearrow dagger
        daleth danger dashcolon dashleftharpoondown dashrightharpoondown DashV Dashv dashV dashv
        DashVDash dashVdash dbkarrow ddagger ddddot dddot ddot ddots ddotseq DDownarrow Ddownarrow
        diagdown diagup diameter diamondbotblack diamondcdot diamondleftarrow diamondleftarrowbar
        diamondleftblack diamondrightblack diamondsuit diamondtopblack dicei diceii diceiii diceiv
        dicev dicevi dingasterisk disin disjquant div divideontimes divslash dot Doteq doteq
        dotequiv dotminus dotplus dotsim dotsminusdots dottedcircle dottedsquare dottimes
        doublebarvee doublebarwedge doubleplus Downarrow downarrow downarrowbar downarrowbarred
        downdasharrow downdownarrows downfishtail downharpoonleft downharpoonleftbar
        downharpoonright downharpoonrightbar downharpoonsleftright downrightcurvedarrow
        downtriangleleftblack downtrianglerightblack downuparrows downupharpoonsleftright
        downwhitearrow downzigzagarrow dprime draftingarrow drbkarrow droang dsol dsub dualmap
        egsdot eighthnote elinters ell elsdot emptysetoarr emptysetoarrl emptysetobar emptysetocirc
        enclosecircle enclosediamond enclosesquare enclosetriangle enleadertwodots eparsl eqcirc
        eqcolon eqdef eqdot eqeq eqeqeq eqgtr eqless eqqgtr eqqless eqqplus eqqsim eqqslantgtr
        eqqslantless eqsim eqslantgtr eqslantless equal equalleftarrow equalparallel
        equalrightarrow Equiv equiv equivDD equivVert equivVvert eqvparsl errbarblackcircle
        errbarblackdiamond errbarblacksquare errbarcircle errbardiamond errbarsquare Eulerconst
        euro Exclam exists fallingdotseq fbowtie fcmp fdiagovnearrow fdiagovrdiag female fint Finv
        fisheye flat fltns forall forks forksnot forkv fourthroot fourvdots fracslash frown
        fullouterjoin Game geq geqq geqqslant geqslant gescc gesdot gesdoto gesdotol gesles gg ggg
        gggnest gimel gla glE gleichstark glj gnapprox gneq gneqq gnsim grave greater gsime gsiml
        Gt gtcc gtcir gtlpar gtquest gtrapprox gtrarr gtrdot gtreqless gtreqqless gtrless gtrsim
        harrowextender hat hatapprox heartsuit Hermaphrodite hermitmatrix hexagon hexagonblack
        hknearrow hknwarrow hksearrow hkswarrow hookleftarrow hookrightarrow horizbar hourglass
        house hrectangle hrectangleblack hslash hyphenbullet hzigzag iiiint iiint iinfin iint Im
        imageof imath in increment infty int intBar intbar intbottom intcap intclockwise intcup
        intercal interleave intextender intlarhk intprod intprodr inttop intx inversebullet
        inversewhitecircle invlazys invnot invwhitelowerhalfcircle invwhiteupperhalfcircle isindot
        isinE isinobar isins isinvb jmath Join kernelcontraction lAngle langle langledot laplac lat
        late lbag lblkbrbrak lBrace lbrace lbracelend lbracemid lbraceuend lBrack lbrack
        lbrackextender lbracklend lbracklltick lbrackubar lbrackuend lbrackultick Lbrbrak lbrbrak
        lceil lcurvyangle Ldsh Leftarrow leftarrow leftarrowapprox leftarrowbackapprox
        leftarrowbsimilar leftarrowless leftarrowonoplus leftarrowplus leftarrowshortrightarrow
        leftarrowsimilar leftarrowsubset leftarrowtail leftarrowtriangle leftarrowx leftbkarrow
        leftcurvedarrow leftdasharrow leftdbkarrow leftdbltail leftdotarrow leftdowncurvedarrow
        leftfishtail leftharpoonaccent leftharpoondown leftharpoondownbar leftharpoonsupdown
        leftharpoonup leftharpoonupbar leftharpoonupdash leftleftarrows leftmoon leftouterjoin
        Leftrightarrow leftrightarrow leftrightarrowcircle leftrightarrows leftrightarrowtriangle
        leftrightharpoondowndown leftrightharpoondownup leftrightharpoons leftrightharpoonsdown
        leftrightharpoonsup leftrightharpoonupdown leftrightharpoonupup leftrightsquigarrow
        leftsquigarrow lefttail leftthreearrows leftthreetimes leftwavearrow leftwhitearrow leq
        leqq leqqslant leqslant lescc lesdot lesdoto lesdotor lesges less lessapprox lessdot
        lesseqgtr lesseqqgtr lessgtr lesssim lfbowtie lfloor lftimes lgblkcircle lgblksquare lgE
        lgroup lgwhtcircle lgwhtsquare linefeed ll llangle llarc llblacktriangle llcorner
        LLeftarrow Lleftarrow lll lllnest llparenthesis lltriangle lmoustache lnapprox lneq lneqq
        lnsim longdashv longdivision Longleftarrow longleftarrow Longleftrightarrow
        longleftrightarrow longleftsquigarrow Longmapsfrom longmapsfrom Longmapsto longmapsto
        Longrightarrow longrightarrow longrightsquigarrow looparrowleft looparrowright lowint
        lozengeminus lParen lparen lparenextender Lparengtr lparenlend lparenless lparenuend lrarc
        lrblacktriangle lrcorner lrtriangle lrtriangleeq Lsh lsime lsimg lsqhook Lt ltcc ltcir
        ltimes ltlarr ltquest ltrivb lvboxline Lvzigzag lvzigzag male maltese mapsdown Mapsfrom
        mapsfrom Mapsto mapsto mapsup mathampersand mathatsign mathcolon mathcomma mathdollar
        matheth mathexclam mathhyphen mathoctothorpe mathparagraph mathpercent mathperiod mathplus
        mathquestion mathratio mathsection mathsemicolon mathslash mathsterling mathunderbar
        mathvisiblespace mathyen mbfA mbfa mbfAlpha mbfalpha mbfB mbfb mbfBeta mbfbeta mbfC mbfc
        mbfChi mbfchi mbfD mbfd mbfDelta mbfdelta mbfDigamma mbfdigamma mbfE mbfe mbfeight
        mbfEpsilon mbfepsilon mbfEta mbfeta mbfF mbff mbffive mbffour mbffrakA mbffraka mbffrakB
        mbffrakb mbffrakC mbffrakc mbffrakD mbffrakd mbffrakE mbffrake mbffrakF mbffrakf mbffrakG
        mbffrakg mbffrakH mbffrakh mbffrakI mbffraki mbffrakJ mbffrakj mbffrakK mbffrakk mbffrakL
        mbffrakl mbffrakM mbffrakm mbffrakN mbffrakn mbffrakO mbffrako mbffrakP mbffrakp mbffrakQ
        mbffrakq mbffrakR mbffrakr mbffrakS mbffraks mbffrakT mbffrakt mbffrakU mbffraku mbffrakV
        mbffrakv mbffrakW mbffrakw mbffrakX mbffrakx mbffrakY mbffraky mbffrakZ mbffrakz mbfG mbfg
        mbfGamma mbfgamma mbfH mbfh mbfI mbfi mbfIota mbfiota mbfitA mbfita mbfitAlpha mbfitalpha
        mbfitB mbfitb mbfitBeta mbfitbeta mbfitC mbfitc mbfitChi mbfitchi mbfitD mbfitd mbfitDelta
        mbfitdelta mbfitE mbfite mbfitEpsilon mbfitepsilon mbfitEta mbfiteta mbfitF mbfitf mbfitG
        mbfitg mbfitGamma mbfitgamma mbfitH mbfith mbfitI mbfiti mbfitIota mbfitiota mbfitJ mbfitj
        mbfitK mbfitk mbfitKappa mbfitkappa mbfitL mbfitl mbfitLambda mbfitlambda mbfitM mbfitm
        mbfitMu mbfitmu mbfitN mbfitn mbfitnabla mbfitNu mbfitnu mbfitO mbfito mbfitOmega
        mbfitomega mbfitOmicron mbfitomicron mbfitP mbfitp mbfitpartial mbfitPhi mbfitphi mbfitPi
        mbfitpi mbfitPsi mbfitpsi mbfitQ mbfitq mbfitR mbfitr mbfitRho mbfitrho mbfitS mbfits
        mbfitsansA mbfitsansa mbfitsansAlpha mbfitsansalpha mbfitsansB mbfitsansb mbfitsansBeta
        mbfitsansbeta mbfitsansC mbfitsansc mbfitsansChi mbfitsanschi mbfitsansD mbfitsansd
        mbfitsansDelta mbfitsansdelta mbfitsansE mbfitsanse mbfitsansEpsilon mbfitsansepsilon
        mbfitsansEta mbfitsanseta mbfitsansF mbfitsansf mbfitsansG mbfitsansg mbfitsansGamma
        mbfitsansgamma mbfitsansH mbfitsansh mbfitsansI mbfitsansi mbfitsansIota mbfitsansiota
        mbfitsansJ mbfitsansj mbfitsansK mbfitsansk mbfitsansKappa mbfitsanskappa mbfitsansL
        mbfitsansl mbfitsansLambda mbfitsanslambda mbfitsansM mbfitsansm mbfitsansMu mbfitsansmu
        mbfitsansN mbfitsansn mbfitsansnabla mbfitsansNu mbfitsansnu mbfitsansO mbfitsanso
        mbfitsansOmega mbfitsansomega mbfitsansOmicron mbfitsansomicron mbfitsansP mbfitsansp
        mbfitsanspartial mbfitsansPhi mbfitsansphi mbfitsansPi mbfitsanspi mbfitsansPsi
        mbfitsanspsi mbfitsansQ mbfitsansq mbfitsansR mbfitsansr mbfitsansRho mbfitsansrho
        mbfitsansS mbfitsanss mbfitsansSigma mbfitsanssigma mbfitsansT mbfitsanst mbfitsansTau
        mbfitsanstau mbfitsansTheta mbfitsanstheta mbfitsansU mbfitsansu mbfitsansUpsilon
        mbfitsansupsilon mbfitsansV mbfitsansv mbfitsansvarepsilon mbfitsansvarkappa
        mbfitsansvarphi mbfitsansvarpi mbfitsansvarrho mbfitsansvarsigma mbfitsansvarTheta
        mbfitsansvartheta mbfitsansW mbfitsansw mbfitsansX mbfitsansx mbfitsansXi mbfitsansxi
        mbfitsansY mbfitsansy mbfitsansZ mbfitsansz mbfitsansZeta mbfitsanszeta mbfitSigma
        mbfitsigma mbfitT mbfitt mbfitTau mbfittau mbfitTheta mbfittheta mbfitU mbfitu mbfitUpsilon
        mbfitupsilon mbfitV mbfitv mbfitvarepsilon mbfitvarkappa mbfitvarphi mbfitvarpi mbfitvarrho
        mbfitvarsigma mbfitvarTheta mbfitvartheta mbfitW mbfitw mbfitX mbfitx mbfitXi mbfitxi
        mbfitY mbfity mbfitZ mbfitz mbfitZeta mbfitzeta mbfJ mbfj mbfK mbfk mbfKappa mbfkappa mbfL
        mbfl mbfLambda mbflambda mbfM mbfm mbfMu mbfmu mbfN mbfn mbfnabla mbfnine mbfNu mbfnu mbfO
        mbfo mbfOmega mbfomega mbfOmicron mbfomicron mbfone mbfP mbfp mbfpartial mbfPhi mbfphi
        mbfPi mbfpi mbfPsi mbfpsi mbfQ mbfq mbfR mbfr mbfRho mbfrho mbfS mbfs mbfsansA mbfsansa
        mbfsansAlpha mbfsansalpha mbfsansB mbfsansb mbfsansBeta mbfsansbeta mbfsansC mbfsansc
        mbfsansChi mbfsanschi mbfsansD mbfsansd mbfsansDelta mbfsansdelta mbfsansE mbfsanse
        mbfsanseight mbfsansEpsilon mbfsansepsilon mbfsansEta mbfsanseta mbfsansF mbfsansf
        mbfsansfive mbfsansfour mbfsansG mbfsansg mbfsansGamma mbfsansgamma mbfsansH mbfsansh
        mbfsansI mbfsansi mbfsansIota mbfsansiota mbfsansJ mbfsansj mbfsansK mbfsansk mbfsansKappa
        mbfsanskappa mbfsansL mbfsansl mbfsansLambda mbfsanslambda mbfsansM mbfsansm mbfsansMu
        mbfsansmu mbfsansN mbfsansn mbfsansnabla mbfsansnine mbfsansNu mbfsansnu mbfsansO mbfsanso
        mbfsansOmega mbfsansomega mbfsansOmicron mbfsansomicron mbfsansone mbfsansP mbfsansp
        mbfsanspartial mbfsansPhi mbfsansphi mbfsansPi mbfsanspi mbfsansPsi mbfsanspsi mbfsansQ
        mbfsansq mbfsansR mbfsansr mbfsansRho mbfsansrho mbfsansS mbfsanss mbfsansseven
        mbfsansSigma mbfsanssigma mbfsanssix mbfsansT mbfsanst mbfsansTau mbfsanstau mbfsansTheta
        mbfsanstheta mbfsansthree mbfsanstwo mbfsansU mbfsansu mbfsansUpsilon mbfsansupsilon
        mbfsansV mbfsansv mbfsansvarepsilon mbfsansvarkappa mbfsansvarphi mbfsansvarpi
        mbfsansvarrho mbfsansvarsigma mbfsansvarTheta mbfsansvartheta mbfsansW mbfsansw mbfsansX
        mbfsansx mbfsansXi mbfsansxi mbfsansY mbfsansy mbfsansZ mbfsansz mbfsanszero mbfsansZeta
        mbfsanszeta mbfscrA mbfscra mbfscrB mbfscrb mbfscrC mbfscrc mbfscrD mbfscrd mbfscrE mbfscre
        mbfscrF mbfscrf mbfscrG mbfscrg mbfscrH mbfscrh mbfscrI mbfscri mbfscrJ mbfscrj mbfscrK
        mbfscrk mbfscrL mbfscrl mbfscrM mbfscrm mbfscrN mbfscrn mbfscrO mbfscro mbfscrP mbfscrp
        mbfscrQ mbfscrq mbfscrR mbfscrr mbfscrS mbfscrs mbfscrT mbfscrt mbfscrU mbfscru mbfscrV
        mbfscrv mbfscrW mbfscrw mbfscrX mbfscrx mbfscrY mbfscry mbfscrZ mbfscrz mbfseven mbfSigma
        mbfsigma mbfsix mbfT mbft mbfTau mbftau mbfTheta mbftheta mbfthree mbftwo mbfU mbfu
        mbfUpsilon mbfupsilon mbfV mbfv mbfvarepsilon mbfvarkappa mbfvarphi mbfvarpi mbfvarrho
        mbfvarsigma mbfvarTheta mbfvartheta mbfW mbfw mbfX mbfx mbfXi mbfxi mbfY mbfy mbfZ mbfz
        mbfzero mbfZeta mbfzeta mdblkcircle mdblkdiamond mdblklozenge mdblksquare mdlgblkcircle
        mdlgblkdiamond mdlgblklozenge mdlgblksquare mdlgwhtcircle mdlgwhtdiamond mdlgwhtlozenge
        mdlgwhtsquare mdsmblkcircle mdsmblksquare mdsmwhtcircle mdsmwhtsquare mdwhtcircle
        mdwhtdiamond mdwhtlozenge mdwhtsquare measangledltosw measangledrtose measangleldtosw
        measanglelutonw measanglerdtose measanglerutone measangleultonw measangleurtone measeq
        measuredangle measuredangleleft measuredrightangle medblackstar medwhitestar mfrakA mfraka
        mfrakB mfrakb mfrakC mfrakc mfrakD mfrakd mfrakE mfrake mfrakF mfrakf mfrakG mfrakg mfrakH
        mfrakh mfraki mfrakJ mfrakj mfrakK mfrakk mfrakL mfrakl mfrakM mfrakm mfrakN mfrakn mfrakO
        mfrako mfrakP mfrakp mfrakQ mfrakq mfrakr mfrakS mfraks mfrakT mfrakt mfrakU mfraku mfrakV
        mfrakv mfrakW mfrakw mfrakX mfrakx mfrakY mfraky mfrakZ mfrakz mho mid midbarvee
        midbarwedge midcir minus minusdot minusfdots minusrdots mitA mita mitAlpha mitalpha mitB
        mitb mitBbbD mitBbbd mitBbbe mitBbbi mitBbbj mitBeta mitbeta mitC mitc mitChi mitchi mitD
        mitd mitDelta mitdelta mitE mite mitEpsilon mitepsilon mitEta miteta mitF mitf mitG mitg
        mitGamma mitgamma mitH mitI miti mitIota mitiota mitJ mitj mitK mitk mitKappa mitkappa mitL
        mitl mitLambda mitlambda mitM mitm mitMu mitmu mitN mitn mitnabla mitNu mitnu mitO mito
        mitOmega mitomega mitOmicron mitomicron mitP mitp mitpartial mitPhi mitphi mitPi mitpi
        mitPsi mitpsi mitQ mitq mitR mitr mitRho mitrho mitS mits mitsansA mitsansa mitsansB
        mitsansb mitsansC mitsansc mitsansD mitsansd mitsansE mitsanse mitsansF mitsansf mitsansG
        mitsansg mitsansH mitsansh mitsansI mitsansi mitsansJ mitsansj mitsansK mitsansk mitsansL
        mitsansl mitsansM mitsansm mitsansN mitsansn mitsansO mitsanso mitsansP mitsansp mitsansQ
        mitsansq mitsansR mitsansr mitsansS mitsanss mitsansT mitsanst mitsansU mitsansu mitsansV
        mitsansv mitsansW mitsansw mitsansX mitsansx mitsansY mitsansy mitsansZ mitsansz mitSigma
        mitsigma mitT mitt mitTau mittau mitTheta mittheta mitU mitu mitUpsilon mitupsilon mitV
        mitv mitvarepsilon mitvarkappa mitvarphi mitvarpi mitvarrho mitvarsigma mitvarTheta
        mitvartheta mitW mitw mitX mitx mitXi mitxi mitY mity mitZ mitz mitZeta mitzeta mlcp models
        modtwosum mp msansA msansa msansB msansb msansC msansc msansD msansd msansE msanse
        msanseight msansF msansf msansfive msansfour msansG msansg msansH msansh msansI msansi
        msansJ msansj msansK msansk msansL msansl msansM msansm msansN msansn msansnine msansO
        msanso msansone msansP msansp msansQ msansq msansR msansr msansS msanss msansseven msanssix
        msansT msanst msansthree msanstwo msansU msansu msansV msansv msansW msansw msansX msansx
        msansY msansy msansZ msansz msanszero mscrA mscra mscrB mscrb mscrC mscrc mscrD mscrd mscrE
        mscre mscrF mscrf mscrG mscrg mscrH mscrh mscrI mscri mscrJ mscrj mscrK mscrk mscrL mscrl
        mscrM mscrm mscrN mscrn mscrO mscro mscrP mscrp mscrQ mscrq mscrR mscrr mscrS mscrs mscrT
        mscrt mscrU mscru mscrV mscrv mscrW mscrw mscrX mscrx mscrY mscry mscrZ mscrz mttA mtta
        mttB mttb mttC mttc mttD mttd mttE mtte mtteight mttF mttf mttfive mttfour mttG mttg mttH
        mtth mttI mtti mttJ mttj mttK mttk mttL mttl mttM mttm mttN mttn mttnine mttO mtto mttone
        mttP mttp mttQ mttq mttR mttr mttS mtts mttseven mttsix mttT mttt mttthree mtttwo mttU mttu
        mttV mttv mttW mttw mttX mttx mttY mtty mttZ mttz mttzero multimap multimapinv mupAlpha
        mupalpha mupBeta mupbeta mupChi mupchi mupDelta mupdelta mupEpsilon mupepsilon mupEta
        mupeta mupGamma mupgamma mupIota mupiota mupKappa mupkappa mupLambda muplambda mupMu mupmu
        mupNu mupnu mupOmega mupomega mupOmicron mupomicron mupPhi mupphi mupPi muppi mupPsi muppsi
        mupRho muprho mupSigma mupsigma mupTau muptau mupTheta muptheta mupUpsilon mupupsilon
        mupvarepsilon mupvarkappa mupvarphi mupvarpi mupvarrho mupvarsigma mupvarTheta mupvartheta
        mupXi mupxi mupZeta mupzeta nabla napprox nasymp natural ncong ne Nearrow nearrow neg
        neovnwarrow neovsearrow nequiv neswarrow neuter nexists ngeq ngtr ngtrless ngtrsim
        nHdownarrow nhpar nHuparrow nhVvert ni niobar nis nisd nLeftarrow nleftarrow
        nLeftrightarrow nleftrightarrow nleq nless nlessgtr nlesssim nmid nni Not notaccent notin
        nparallel npolint nprec npreccurlyeq nRightarrow nrightarrow nsim nsime nsimeq nsqsubseteq
        nsqsupseteq nsubset nsubseteq nsucc nsucccurlyeq nsupset nsupseteq ntrianglelefteq
        ntrianglerighteq nvartriangleleft nvartriangleright nVDash nVdash nvDash nvdash nvinfty
        nVleftarrow nvLeftarrow nvleftarrow nVleftarrowtail nvleftarrowtail nVleftrightarrow
        nvLeftrightarrow nvleftrightarrow nVrightarrow nvRightarrow nvrightarrow nVrightarrowtail
        nvrightarrowtail nVtwoheadleftarrow nvtwoheadleftarrow nVtwoheadleftarrowtail
        nvtwoheadleftarrowtail nVtwoheadrightarrow nvtwoheadrightarrow nVtwoheadrightarrowtail
        nvtwoheadrightarrowtail Nwarrow nwarrow nwovnearrow nwsearrow obar obot obrbrak obslash
        ocirc ocommatopright odiv odot odotslashdot ogreaterthan oiiint oiint oint ointctrclockwise
        olcross olessthan ominus operp oplus opluslhrim oplusrhrim origof oslash Otimes otimes
        otimeshat otimeslhrim otimesrhrim oturnedcomma overbar overbrace overbracket overleftarrow
        overleftharpoon overleftrightarrow overparen overrightarrow overrightharpoon ovhook
        parallel parallelogram parallelogramblack parsim partial partialmeetcontraction pentagon
        pentagonblack perp perps pitchfork Planckconst plusdot pluseqq plushat plussim plussubtwo
        plustrif pm pointint postalmark Prec prec precapprox preccurlyeq preceq preceqq precnapprox
        precneq precneqq precnsim precsim prime prod profline profsurf PropertyLine propto prurel
        pullback pushout QED qprime quarternote questeq Question rAngle rangle rangledot
        rangledownzigzagarrow rbag rblkbrbrak rBrace rbrace rbracelend rbracemid rbraceuend rBrack
        rbrack rbrackextender rbracklend rbracklrtick rbrackubar rbrackuend rbrackurtick Rbrbrak
        rbrbrak rceil rcurvyangle rdiagovfdiag rdiagovsearrow Rdsh Re revangle revangleubar
        revemptyset reversesolidus revnmid rfbowtie rfloor rftimes rgroup rightangle rightanglemdot
        rightanglesqr Rightarrow rightarrow rightarrowapprox rightarrowbackapprox rightarrowbar
        rightarrowbsimilar rightarrowdiamond rightarrowgtr rightarrowonoplus rightarrowplus
        rightarrowshortleftarrow rightarrowsimilar rightarrowsupset rightarrowtail
        rightarrowtriangle rightarrowx rightbkarrow rightcurvedarrow rightdasharrow rightdbltail
        rightdotarrow rightdowncurvedarrow rightfishtail rightharpoonaccent rightharpoondown
        rightharpoondownbar rightharpoonsupdown rightharpoonup rightharpoonupbar rightharpoonupdash
        rightimply rightleftarrows rightleftharpoons rightleftharpoonsdown rightleftharpoonsup
        rightmoon rightouterjoin rightpentagon rightpentagonblack rightrightarrows rightsquigarrow
        righttail rightthreearrows rightthreetimes rightwavearrow rightwhitearrow ringplus
        risingdotseq rmoustache rParen rparen rparenextender rparengtr rparenlend Rparenless
        rparenuend rppolint rrangle RRightarrow Rrightarrow rrparenthesis Rsh rsolbar rsqhook rsub
        rtimes rtriltri ruledelayed rvboxline Rvzigzag rvzigzag sansLmirrored sansLturned scpolint
        scurel Searrow searrow seovnearrow setminus sharp shortdowntack shortlefttack
        shortrightarrowleftarrow shortuptack shuffle sim sime simeq simgE simgtr similarleftarrow
        similarrightarrow simlE simless simminussim simneqq simplus simrdots sinewave
        smallblacktriangleleft smallblacktriangleright smallin smallni smalltriangleleft
        smalltriangleright smashtimes smblkcircle smblkdiamond smblklozenge smblksquare smeparsl
        smile smt smte smwhitestar smwhtcircle smwhtdiamond smwhtlozenge smwhtsquare spadesuit
        sphericalangle sphericalangleup Sqcap sqcap Sqcup sqcup sqint sqlozenge sqrt sqrtbottom
        sqsubset sqsubseteq sqsubsetneq sqsupset sqsupseteq sqsupsetneq squarebotblack
        squarecrossfill squarehfill squarehvfill squareleftblack squarellblack squarellquad
        squarelrblack squarelrquad squareneswfill squarenwsefill squarerightblack squaretopblack
        squareulblack squareulquad squareurblack squareurquad squarevfill squoval sslash star
        stareq strns subedot submult subrarr Subset subset subsetapprox subsetcirc subsetdot
        subseteq subseteqq subsetneq subsetneqq subsetplus subsim subsub subsup Succ succ
        succapprox succcurlyeq succeq succeqq succnapprox succneq succneqq succnsim succsim sum
        sumbottom sumint sumtop sun supdsub supedot suphsol suphsub suplarr supmult Supset supset
        supsetapprox supsetcirc supsetdot supseteq supseteqq supsetneq supsetneqq supsetplus supsim
        supsub supsup surd Swarrow swarrow talloblong therefore thermod threedangle threedotcolon
        threeunderdot tieconcat tieinfty tilde times timesbar tminus toea tona top topbot topcir
        topfork topsemicircle tosa towa tplus trapezium trianglecdot triangledown triangleleft
        triangleleftblack trianglelefteq triangleminus triangleodot triangleplus triangleq
        triangleright trianglerightblack trianglerighteq triangles triangleserifs triangletimes
        triangleubar tripleplus trprime trslash turnangle turnediota turnednot twocaps twocups
        twoheaddownarrow twoheadleftarrow twoheadleftarrowtail twoheadleftdbkarrow twoheadmapsfrom
        twoheadmapsto twoheadrightarrow twoheadrightarrowtail twoheaduparrow twoheaduparrowcircle
        twolowline twonotes typecolon ubrbrak ularc ulblacktriangle ulcorner ultriangle uminus
        underbrace underbracket underleftarrow underleftharpoondown underleftrightarrow underparen
        underrightarrow underrightharpoondown unicodecdots unicodeellipsis upand Uparrow uparrow
        uparrowbarred uparrowoncircle upbackepsilon updasharrow upDigamma updigamma Updownarrow
        updownarrow updownarrowbar updownarrows updownharpoonleftleft updownharpoonleftright
        updownharpoonrightleft updownharpoonrightright updownharpoonsleftright upfishtail
        upharpoonleft upharpoonleftbar upharpoonright upharpoonrightbar upharpoonsleftright upin
        upint uplus uprightcurvearrow upuparrows upwhitearrow urarc urblacktriangle urcorner
        urtriangle UUparrow Uuparrow varbarwedge varcarriagereturn varclubsuit vardiamondsuit
        vardoublebarwedge varheartsuit varhexagon varhexagonblack varhexagonlrbonds varisinobar
        varisins varlrtriangle varniobar varnis varnothing varointclockwise varspadesuit varstar
        vartriangle vartriangleleft vartriangleright varVdash varveebar Vbar vBar vBarv
        vbraceextender vbrtri VDash Vdash vDash vdash vDdash vdots vec vectimes Vee vee veebar
        veedot veedoublebar veeeq veemidvert veeodot veeonvee veeonwedge Vert vert vertoverlay
        viewdata vlongdash vrectangle vrectangleblack Vvdash Vvert vysmblkcircle vysmblksquare
        vysmwhtcircle vysmwhtsquare vzigzag Wedge wedge wedgebar wedgedot wedgedoublebar
        wedgemidvert wedgeodot wedgeonwedge wedgeq whitearrowupfrombar whiteinwhitetriangle
        whitepointerleft whitepointerright whitesquaretickleft whitesquaretickright whthorzoval
        whtvertoval wideangledown wideangleup widebreve widebridgeabove widecheck widehat
        wideoverbar widetilde wideutilde wp wr xbsol xsol Yup Zbar zcmp zpipe zproject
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

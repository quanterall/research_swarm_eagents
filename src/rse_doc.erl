%% rse_doc.erl
%% A paper as data, and what it is written out as: Markdown, LaTeX (an arXiv-like layout,
%% for pdflatex) and, where a LaTeX is to be had, a PDF.
%%
%%   #{title, authors, date, note, abstract, keywords, sections => [{Heading, [Block]}], refs => [Ref]}
%%   Block  {text, T}: paragraphs, "- " bullets, "## " subheadings, **bold**, [1, 2] citations
%%          {table, Caption, [{Column, Share of the width}], [[Cell]]}
%%          {bars, Caption, [{Label, N}]}
%%   Ref    #{n, text, url, label, note}
%%
%% Every text is escaped here: nothing found on the web or written by a model reaches LaTeX
%% as a command, or Markdown as a link or an image.
-module(rse_doc).
-export([md/1, tex/1, pdf/2, escape/1]).

-define(LATEX_S, "100").

%% -- Markdown ------------------------------------------------------------------------------

md(#{title := T, authors := As, date := D, note := N, abstract := A, keywords := K, sections := Ss, refs := Rs} = Doc) ->
    ["# ", safe(T), "\n\n", safe(iolist_to_binary(lists:join(", ", As))), " · ", D, "  \n*", safe(N), "*\n\n## Abstract\n\n", safe(A), "\n\n",
     [["**Keywords:** ", safe(K), "\n\n"] || K =/= <<>>],
     [["## ", integer_to_list(I), ". ", safe(H), "\n\n", [md_block(B) || B <- Bs]] || {I, {H, Bs}} <- lists:enumerate(Ss)],
     [["## Appendix ", $A + I, ". ", safe(H), "\n\n", [md_block(B) || B <- Bs]] || {I, {H, Bs}} <- lists:enumerate(0, maps:get(appendix, Doc, []))],
     "## References\n\n",
     [["[", integer_to_list(I), "] ", safe(X), case U of <<>> -> []; _ -> [" <", url(U), ">"] end, [[" *", safe(Nt), "*"] || Nt =/= <<>>], "\n\n"]
      || #{n := I, text := X, url := U, note := Nt} <- Rs]].

md_block({text, T}) -> [re:replace(safe(T), <<"^#+ ">>, <<"### ">>, [global, multiline]), "\n\n"];
md_block({table, Cap, Cols, Rows}) ->
    ["**", safe(Cap), "**\n\n| ", lists:join(" | ", [cell(C) || {C, _} <- Cols]), " |\n|", ["---|" || _ <- Cols], "\n",
     [["| ", lists:join(" | ", [cell(C) || C <- R]), " |\n"] || R <- Rows], "\n"];
md_block({bars, Cap, Bars}) -> md_block({table, Cap, [{<<>>, 0.5}, {<<"papers">>, 0.2}], [[L, integer_to_binary(N)] || {L, N} <- Bars]}).

safe(B) -> binary:replace(binary:replace(rse_text:to_bin(B), <<"<">>, <<"&lt;">>, [global]), <<"](">>, <<"] (">>, [global]).
cell(C) -> re:replace(safe(C), <<"\\s*[|\\n]\\s*">>, <<" / ">>, [global, {return, binary}]).
url(U) -> re:replace(U, <<"[<>\\s\\\\{}^`\"|]">>, <<"%20">>, [global, {return, binary}]).

%% -- LaTeX ------------------------------------------------------------------------------------

tex(#{title := T, authors := As, date := D, note := N, abstract := A, keywords := K, sections := Ss, refs := Rs} = Doc) ->
    %% a paper written in a Cyrillic language needs its own font encoding; a name or two is spelled out
    Cyr = cyrillic(A),
    X = fun(B) -> tex_text(B, Cyr) end,
    Section = fun({H, Bs}) -> ["\n\\section{", X(H), "}\n", [tex_block(B, Cyr) || B <- Bs]] end,
    unicode:characters_to_binary([
        "\\documentclass[10pt,a4paper]{article}\n"
        "\\usepackage[utf8]{inputenc}", case Cyr of true -> "\\usepackage[T1,T2A]{fontenc}"; false -> "\\usepackage[T1]{fontenc}\\usepackage{lmodern}\\usepackage{mathptmx}" end,
        "\\usepackage{textcomp}\\usepackage[margin=2.2cm]{geometry}\n"
        "\\usepackage{amsmath,amssymb,booktabs,longtable,array,xcolor}\\usepackage[font=small,labelfont=bf]{caption}\n"
        "\\usepackage[colorlinks=true,linkcolor=blue!50!black,citecolor=blue!50!black,urlcolor=blue!50!black]{hyperref}\n"
        "\\setlength{\\emergencystretch}{3em}\n"
        "\\title{\\textbf{", X(T), "}}\n\\author{", lists:join(" \\and ", [X(Z) || Z <- As]), "}\n\\date{", D, "\\\\ \\small ", X(N), "}\n"
        "\\begin{document}\\maketitle\n\\begin{abstract}\n", inline(A, Cyr), "\n\\end{abstract}\n",
        [["\\noindent\\textbf{Keywords:} ", X(K), "\n"] || K =/= <<>>],
        [Section(S) || S <- Ss], [["\n\\appendix", [Section(S) || S <- As1]] || [_ | _] = As1 <- [maps:get(appendix, Doc, [])]],
        "\n\\begin{thebibliography}{99}\\small\n",
        [["\\bibitem{p", integer_to_list(I), "} ", X(Tx),
          case U of <<>> -> []; _ -> [" \\href{", tex_url(U), "}{", X(L), "}."] end, [[" \\emph{", X(Nt), "}"] || Nt =/= <<>>], "\n"]
         || #{n := I, text := Tx, url := U, label := L, note := Nt} <- Rs],
        "\\end{thebibliography}\n\\end{document}\n"]).

tex_block({text, T}, C) -> lines(binary:split(T, <<"\n">>, [global]), false, C);
tex_block({table, Cap, Cols, Rows}, C) ->
    Head = [lists:join(" & ", [["\\textbf{", tex_text(H, C), "}"] || {H, _} <- Cols]), " \\\\\\midrule\n"],
    ["{\\small\\begin{longtable}{@{}", [io_lib:format(">{\\raggedright\\arraybackslash}p{~.3f\\textwidth}", [W]) || {_, W} <- Cols], "@{}}\n\\caption{",
     tex_text(Cap, C), "}\\\\\\toprule\n", Head, "\\endfirsthead\\toprule\n", Head, "\\endhead\\bottomrule\\endfoot\n",
     %% {}: a row that begins with "[" is not the last one's \\[length]
     [["{}", lists:join(" & ", [inline(X, C) || X <- R]), " \\\\\n"] || R <- Rows], "\\end{longtable}}\n"];
tex_block({bars, Cap, Bars}, C) ->
    Max = lists:max([1 | [N || {_, N} <- Bars]]),
    ["\\begin{center}\\begin{minipage}{\\textwidth}\\centering\\small\\captionof{figure}{", tex_text(Cap, C), "}\n\\begin{tabular}{@{}r@{\\hspace{6pt}}l@{}}\n",
     [[tex_text(L, C), " & \\textcolor{blue!50!black}{\\rule{", io_lib:format("~.3f", [0.6 * N / Max]), "\\textwidth}{1.4ex}} ", integer_to_list(N), "\\\\\n"]
      || {L, N} <- Bars], "\\end{tabular}\\end{minipage}\\end{center}\n"].

%% paragraphs, bullets, subheadings
lines([], true, _) -> "\\end{itemize}\n";
lines([], false, _) -> [];
lines([L0 | T], In, C) ->
    L = string:trim(L0),
    case re:run(L, <<"^(#+|[-*•]) +(.+)$"/utf8>>, [unicode, {capture, [1, 2], binary}]) of
        {match, [<<"#", _/binary>>, H]} -> [["\\end{itemize}\n" || In], "\\subsection{", tex_text(H, C), "}\n" | lines(T, false, C)];
        {match, [_, B]} -> [["\\begin{itemize}\n" || not In], "\\item ", inline(B, C), "\n" | lines(T, true, C)];
        nomatch when L =:= <<>>, In -> lines(T, In, C);
        nomatch when L =:= <<>> -> ["\n" | lines(T, In, C)];
        nomatch -> [["\\end{itemize}\n" || In], inline(L, C), "\n\n" | lines(T, false, C)]
    end.

inline(B, C) ->
    [case P of
         <<"**", R/binary>> when byte_size(R) > 2 -> ["\\textbf{", tex_text(binary:part(R, 0, byte_size(R) - 2), C), "}"];
         <<"[", D, _/binary>> when D >= $0, D =< $9 ->
             ["\\cite{", lists:join(",", [["p", N] || N <- string:lexemes(P, "[], ")]), "}"];
         _ -> tex_text(P, C)
     end || P <- re:split(rse_text:to_bin(B), <<"(\\*\\*[^*]+\\*\\*|\\[[0-9][0-9, ]*\\])">>, [{return, binary}]), P =/= <<>>].

escape(B) -> unicode:characters_to_binary(tex_text(B, false)).

%% words of a script that these fonts do not have are named so, not printed as question marks
tex_text(B, Cyr) -> tex_chars(unicode:characters_to_list(rse_text:utf8(rse_text:to_bin(B))), Cyr).

tex_chars([], _) -> [];
tex_chars([C | T], Cyr) ->
    case tex_char(C, Cyr) of
        "?" when C =/= $? ->
            case foreign(C) of
                true ->
                    {Run, Rest} = lists:splitwith(fun(X) -> X =:= $\s orelse foreign(X) end, T),
                    ["[non-Latin text]", [" " || Run =/= [], lists:last(Run) =:= $\s] | tex_chars(Rest, Cyr)];
                false -> ["[?]" | tex_chars(T, Cyr)]
            end;
        X -> [X | tex_chars(T, Cyr)]
    end.

%% Hebrew, Arabic, Indic, ... ; Chinese, Japanese, Korean and their punctuation
foreign(C) -> (C >= 16#530 andalso C < 16#1D00) orelse (C >= 16#2E80 andalso C < 16#FB00) orelse (C >= 16#FF00 andalso C < 16#FFF0) orelse (C >= 16#20000 andalso C < 16#32000).

tex_char($\\, _) -> "\\textbackslash{}";
tex_char($^, _) -> "\\textasciicircum{}";
tex_char($~, _) -> "\\textasciitilde{}";
tex_char(C, _) when C =:= ${; C =:= $}; C =:= $$; C =:= $&; C =:= $#; C =:= $%; C =:= $_ -> [$\\, C];
tex_char($", _) -> "\\textquotedbl{}";
tex_char(C, _) when C =:= $<; C =:= $>; C =:= $| -> ["\\ensuremath{", case C of $| -> "|"; _ -> C end, "}"];
tex_char($\t, _) -> " ";
tex_char($\n, _) -> "\n";
tex_char(C, _) when C < 32; C =:= 127 -> [];
tex_char(C, _) when C < 127 -> C;
tex_char(C, true) when C >= 16#400, C =< 16#45F -> C;
tex_char(C, _) when C >= 16#A1, C =< 16#17F, C =/= 16#AD, C =/= 16#127, C =/= 16#138, C =/= 16#149, C =/= 16#167, C =/= 16#17F -> C;
tex_char(C, Cyr) ->
    case maps:find(C, chars()) of
        {ok, {math, M}} -> ["\\ensuremath{", M, "}"];
        {ok, T} -> T;
        error ->
            %% a letter without its marks, or a wide form in its plain one
            case [X || X <- unicode:characters_to_nfkd_list([C]), X =/= C, not (X >= 16#300 andalso X =< 16#36F)] of
                [] when C >= 16#300, C =< 16#36F; C =:= 16#AD; C >= 16#200B, C =< 16#200F; C =:= 16#FEFF -> [];
                [] -> "?";
                L -> [tex_char(X, Cyr) || X <- L]
            end
    end.

chars() ->
    case persistent_term:get(?MODULE, none) of
        none ->
            Greek = lists:zip(lists:seq(16#3B1, 16#3C9),
                ["alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu", "xi", none, "pi",
                 "rho", "varsigma", "sigma", "tau", "upsilon", "phi", "chi", "psi", "omega"]),
            Upper = [{16#393, "Gamma"}, {16#394, "Delta"}, {16#398, "Theta"}, {16#39B, "Lambda"}, {16#39E, "Xi"}, {16#3A0, "Pi"}, {16#3A3, "Sigma"},
                     {16#3A6, "Phi"}, {16#3A8, "Psi"}, {16#3A9, "Omega"}, {16#2126, "Omega"}],
            Latin = lists:zip([16#391, 16#392, 16#395, 16#396, 16#397, 16#399, 16#39A, 16#39C, 16#39D, 16#39F, 16#3A1, 16#3A4, 16#3A5, 16#3A7, 16#3BF], "ABEZHIKMNOPTYXo"),
            Ops = [{$≈, "approx"}, {$≤, "leq"}, {$≥, "geq"}, {$≠, "neq"}, {$∞, "infty"}, {$→, "rightarrow"}, {$←, "leftarrow"}, {$↔, "leftrightarrow"},
                   {$⇒, "Rightarrow"}, {$∑, "sum"}, {$∏, "prod"}, {$∫, "int"}, {$√, "surd"}, {$∂, "partial"}, {$∇, "nabla"}, {$∈, "in"}, {$∼, "sim"},
                   {$≡, "equiv"}, {$∝, "propto"}, {$⋅, "cdot"}, {$∙, "cdot"}, {$ϕ, "phi"}, {$ϵ, "epsilon"}, {$≲, "lesssim"}, {$≳, "gtrsim"},
                   {$↑, "uparrow"}, {$↓, "downarrow"}, {$⊗, "otimes"}, {$⊙, "odot"}, {$∗, "ast"}, {$ℓ, "ell"}, {$ℏ, "hslash"}, {$ħ, "hslash"}, {$≪, "ll"}, {$≫, "gg"},
                   {$′, "prime"}, {$∥, "parallel"}, {$⊥, "perp"}, {$∪, "cup"}, {$∩, "cap"}, {$⊂, "subset"}, {$∀, "forall"}, {$∃, "exists"}],
            Sub = [{16#2080 + I, ["_{", $0 + I, "}"]} || I <- lists:seq(0, 9)] ++ [{16#208A, "_{+}"}, {16#208B, "_{-}"}, {$ₓ, "_{x}"}, {$ₙ, "_{n}"}],
            Sup = [{16#2070, "^{0}"}, {$ⁿ, "^{n}"}, {16#207A, "^{+}"}, {16#207B, "^{-}"}] ++ [{16#2070 + I, ["^{", $0 + I, "}"]} || I <- lists:seq(4, 9)],
            Plain = [{160, "~"}, {16#2009, " "}, {16#202F, " "}, {16#2002, " "}, {16#2003, " "}, {16#2010, "-"}, {16#2011, "-"}, {16#2012, "--"},
                     {16#2013, "--"}, {16#2014, "---"}, {16#2018, "`"}, {16#2019, "'"}, {16#201C, "``"}, {16#201D, "''"}, {16#201E, "\\quotedblbase{}"},
                     {16#2026, "\\ldots{}"}, {16#2022, "\\textbullet{}"}, {16#20AC, "EUR "}, {16#2122, "\\texttrademark{}"}, {16#2032, "'"}],
            Cyr = lists:zip("абвгдежзийклмнопрстуфхцчшщъыьэюя",
                            ["a", "b", "v", "g", "d", "e", "zh", "z", "i", "y", "k", "l", "m", "n", "o", "p", "r", "s", "t", "u", "f", "h", "ts", "ch", "sh",
                             "sht", "a", "y", "", "e", "yu", "ya"]) ++ [{$ё, "yo"}, {$і, "i"}, {$ї, "yi"}, {$є, "ye"}],
            M = maps:from_list(
                [{C, {math, [$\\, N]}} || {C, N} <- Greek ++ Upper ++ Ops, N =/= none] ++ [{C, [L]} || {C, L} <- Latin]
                ++ [{C, {math, S}} || {C, S} <- Sub ++ Sup] ++ [{16#2212, {math, "-"}}] ++ Plain ++ Cyr
                ++ [{C, string:titlecase(L)} || {C0, L} <- Cyr, [C] <- [string:uppercase([C0])]]),
            persistent_term:put(?MODULE, M),
            M;
        M -> M
    end.

cyrillic(B) ->
    L = unicode:characters_to_list(rse_text:to_bin(B)),
    3 * length([1 || C <- L, C >= 16#400, C =< 16#4FF]) > length(L).

tex_url(U) -> re:replace(re:replace(url(U), <<"%">>, <<"\\\\%">>, [global, {return, binary}]), <<"[#&_~$]">>, <<"\\\\&">>, [global, {return, binary}]).

%% -- the PDF ------------------------------------------------------------------------------------

%% Dir/Name.tex to Dir/Name.pdf, without a shell and without LaTeX's own \write18: ok | {error, Why}
pdf(Dir0, Name) ->
    Dir = filename:absname(Dir0),
    Tex = ["-no-shell-escape", "-interaction=nonstopmode", Name ++ ".tex"],
    case {rse_cfg:get(latex), os:find_executable("timeout"), os:find_executable("pdflatex"), os:find_executable("docker")} of
        {none, _, _, _} -> {error, <<"no LaTeX is set">>};
        {_, false, _, _} -> {error, <<"no timeout command">>};
        {{docker, _}, _, _, false} -> {error, <<"no docker">>};
        {{docker, Image}, T, _, D} ->
            Me = string:trim(os:cmd("id -u")) ++ ":" ++ string:trim(os:cmd("id -g")),
            run(T, [D, "run", "--rm", "--network", "none", "--memory", "1g", "--user", Me, "-e", "HOME=/tmp", "-v", Dir ++ ":/w", "-w", "/w",
                    "--entrypoint", "pdflatex", rse_text:str(Image) | Tex], Dir, Name);
        {auto, _, false, _} -> {error, <<"no pdflatex on this node">>};
        {auto, T, L, _} -> run(T, [L | Tex], Dir, Name)
    end.

run(Timeout, Args, Dir, Name) ->
    Pdf = filename:join(Dir, Name ++ ".pdf"),
    _ = file:delete(Pdf),
    %% twice: the citations' numbers are known after the first; an error in one line still gives a PDF
    _ = [once(Timeout, ["-k", "5", ?LATEX_S | Args], Dir) || _ <- [1, 2]],
    [_ = file:delete(filename:join(Dir, Name ++ E)) || E <- [".aux", ".out"]],
    case filelib:file_size(Pdf) of 0 -> {error, <<"LaTeX gave no PDF; see paper.log">>}; _ -> ok end.

once(Exe, Args, Dir) ->
    P = open_port({spawn_executable, Exe}, [{args, Args}, {cd, Dir}, exit_status, stderr_to_stdout, binary]),
    wait(P).
wait(P) -> receive {P, {data, _}} -> wait(P); {P, {exit_status, S}} -> S end.

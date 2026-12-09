using TOML, Printf, Dates
include(joinpath(@__DIR__, "..", "src", "ProjetoOI.jl"))
using .ProjetoOI

const RAIZ = normpath(joinpath(@__DIR__, ".."))
const PARES = [(9//20,11//20),(7//20,13//20),(1//4,3//4),(3//20,17//20),(1//20,19//20)]

function carregar_instancias(arquivo)
    instancias = Instancia[]
    for raw in TOML.parsefile(arquivo)["instancias"]
        c = custos_euclidianos(raw["coordenadas"])
        demandas = [Demanda([0],[1])]
        for (k,d) in enumerate(raw["demandas"])
            d["vertice"] == k+1 || error("Demandas devem estar em ordem dos vertices")
            push!(demandas,Demanda(d["valores"],d["probabilidades"]))
        end
        b = haskey(raw,"b") ? racional(raw["b"]) : sum(c[1,2:end]) // BigInt(size(c,1)-1)
        push!(instancias,Instancia(raw["nome"],c,demandas,raw["Q"],b))
    end
    allunique(i.nome for i in instancias) || error("Nomes de instancias devem ser unicos")
    instancias
end

function configuracoes()
    cs = NamedTuple[
        (nome="classica",chave="classica",inferior="",superior="",theta_risco="",politica=PoliticaClassica()),
        (nome="distancia",chave="distancia",inferior="",superior="",theta_risco="",politica=PoliticaDistancia()),
    ]
    for (k,(lo,hi)) in enumerate(PARES)
        push!(cs,(nome="hibrida",chave="hibrida_$k",inferior=lo,superior=hi,theta_risco="",politica=Politica(lo,hi)))
        push!(cs,(nome="risco",chave="risco_$k",inferior="",superior="",theta_risco=hi,politica=PoliticaRisco(hi)))
    end
    cs
end

fracao(x::Rational) = "$(numerator(x))/$(denominator(x))"
decimal(x::Rational) = @sprintf("%.8f",Float64(x))
decimal(x::AbstractFloat) = @sprintf("%.8f",x)
decimal(x) = string(x)
function celula_csv(x)
    s = decimal(x)
    occursin(r"[,\"\n\r]",s) ? "\""*replace(s,"\""=>"\"\"")*"\"" : s
end
function escrever_csv(arquivo, linhas)
    isempty(linhas) && error("Tabela vazia")
    open(arquivo,"w") do io
        println(io,join(string.(keys(first(linhas))),","))
        for linha in linhas
            println(io,join(celula_csv.(values(linha)),","))
        end
    end
end
utc() = Dates.format(now(UTC),"yyyy-mm-ddTHH:MM:SS")*"Z"


function criar_saida(rotulo)
    occursin(r"^[A-Za-z0-9_-]+$", rotulo) || error("Rótulo inválido")
    pasta = joinpath(RAIZ, "saidas")
    mkpath(pasta)
    saida = joinpath(pasta, rotulo)
    ispath(saida) && error("A pasta de saída já existe. Use outro rótulo.")
    mkdir(saida)
    return saida
end

function cronometrar_busca(f)
    inicio = time_ns()
    resultado = f()
    return resultado, (time_ns()-inicio)/1e9
end

function registrar_linha(arquivo, linha)
    if !isfile(arquivo)
        escrever_csv(arquivo,[linha])
    else
        open(arquivo,"a") do io
            println(io,join(celula_csv.(values(linha)),","))
        end
    end
end

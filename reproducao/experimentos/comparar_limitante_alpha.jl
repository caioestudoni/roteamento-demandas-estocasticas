using Statistics
include(joinpath(@__DIR__,"ampliar_instancias_mestre.jl"))
include(joinpath(@__DIR__,"..","src","IntegerLShaped.jl"))
using .IntegerLShaped

const BLOCOS_ALPHA = (0,3,4,5)
const TAMANHOS_ALPHA = (8,10,12)
const CONFIGS_ALPHA = ("classica","distancia","hibrida_1","risco_1")
const RODADAS_ALPHA = 3
const PRAZO_ALPHA = 20.0
const ARQUIVO_AMPLIACAO = "resultados/ampliacao/dados_utilizados.toml"
const ARQUIVO_REFERENCIAS = "resultados/validacao_integer_l_shaped/validacao.csv"

function referencias_alpha()
    cabecalho,linhas = Iterators.peel(eachline(joinpath(RAIZ,ARQUIVO_REFERENCIAS)))
    campos = split(cabecalho,',')
    referencias = Dict{Tuple{String,String},Rational{BigInt}}()
    for linha in linhas
        row = Dict(zip(campos,split(linha,',')))
        if parse(Int,row["clientes"]) in (8,10) && row["configuracao"] in CONFIGS_ALPHA
            row["status"]=="otimo" || error("Referencia arquivada sem certificado")
            custo = racional(row["total_exato"])
            chave = (row["instancia"],row["configuracao"])
            get!(referencias,chave,custo)==custo || error("Referencias arquivadas divergiram")
        end
    end
    length(referencias)==24 || error("Cobertura incorreta nas referencias de 8 e 10")
    return referencias
end

function resumir_alpha(linhas)
    totais = NamedTuple[]
    for n in (TAMANHOS_ALPHA...,0), bloco in BLOCOS_ALPHA
        dados = filter(r -> r.bloco==bloco && (n==0 || r.clientes==n),linhas)
        rodadas = [filter(r -> r.rodada==k,dados) for k in 1:RODADAS_ALPHA]
        med(campo) = median(sum(getproperty(r,campo) for r in rodada) for rodada in rodadas)
        push!(totais,(clientes=n==0 ? "total" : string(n),bloco,configuracoes=length(first(rodadas)),
            certificados_minimo=minimum(count(r -> r.status=="otimo",rodada) for rodada in rodadas),
            segundos=med(:segundos),nos=med(:nos),avaliacoes=med(:avaliacoes),
            cortes_alpha=med(:cortes_alpha),cortes_alpha_fracionarios=med(:cortes_alpha_fracionarios),
            estados_alpha=med(:estados_alpha),segundos_alpha=med(:segundos_alpha)))
    end
    return totais
end

function comparar_alpha(rotulo)
    Threads.nthreads()==1 || error("Execute com --threads=1")
    saida = criar_saida(rotulo)
    inicio = utc()
    novo = gerar_instancias(TAMANHOS_ALPHA)
    antigos = TOML.parsefile(joinpath(RAIZ,ARQUIVO_AMPLIACAO))["instancias"]
    filter(i -> length(i["demandas"])<12,novo["instancias"])==antigos || error("Instancias antigas mudaram")
    arquivo_dados = joinpath(saida,"dados_utilizados.toml")
    open(arquivo_dados,"w") do io
        TOML.print(io,novo;sorted=true)
    end
    instancias = sort!(carregar_instancias(arquivo_dados);by=i -> (length(i.demandas),i.nome))
    configs = filter(c -> c.chave in CONFIGS_ALPHA,configuracoes())
    casos = [(;i,c) for i in instancias for c in configs]
    referencias = referencias_alpha()
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    versao = MOI.get(optimizer(),MOI.SolverVersion())

    resolver_mestre(first(instancias), first(configs).politica; optimizer,
                    limite_segundos=PRAZO_ALPHA)
    for caso in casos
        i,c = caso.i,caso.c
        length(i.demandas)==13 || continue
        r = resolver_mestre(i,c.politica;optimizer,limite_segundos=PRAZO_ALPHA)
        certificado = r.limite_inferior==r.melhor.total
        chave = (i.nome,c.chave)
        certificado && (referencias[chave]=r.melhor.total)
        registrar_linha(joinpath(saida,"referencia_n12.csv"),(instancia=i.nome,configuracao=c.chave,
            certificado,total=fracao(r.melhor.total),limite=fracao(r.limite_inferior)))
    end
    println("Referencias prontas. Inicio do aquecimento.")
    flush(stdout)
    for c in configs, bloco in BLOCOS_ALPHA
        resolver_integer_l_shaped(first(instancias),c.politica;optimizer,limite_segundos=PRAZO_ALPHA,
                                  tamanho_bloco_alpha=bloco)
    end

    linhas = NamedTuple[]
    intervalos = Dict{Tuple{String,String},Tuple{Rational{BigInt},Rational{BigInt}}}()
    for rodada in 1:RODADAS_ALPHA
        GC.gc()
        for (k,caso) in enumerate(casos)
            i,c = caso.i,caso.c
            chave = (i.nome,c.chave)
            for bloco in circshift(collect(BLOCOS_ALPHA),k+rodada-2)
                r,segundos = cronometrar_busca(() -> resolver_integer_l_shaped(i,c.politica;optimizer,
                    limite_segundos=PRAZO_ALPHA,tamanho_bloco_alpha=bloco))
                inferior,superior = r.limite_inferior,r.melhor.total
                if haskey(referencias,chave)
                    opt = referencias[chave]
                    inferior<=opt<=superior || error("Intervalo invalido em $chave/bloco $bloco")
                end
                ant = get(intervalos,chave,(inferior,superior))
                intervalo = (max(ant[1],inferior),min(ant[2],superior))
                intervalo[1]<=intervalo[2] || error("Resultados divergiram em $chave")
                intervalos[chave] = intervalo
                if rodada==1 && bloco==0
                    r.melhor.metricas==enumerar_cenarios(i,r.melhor.rota,c.politica).metricas ||
                        error("Conferencia da rota por cenarios divergiu em $chave")
                end
                linha = (instancia=i.nome,clientes=length(i.demandas)-1,configuracao=c.chave,rodada,bloco,
                    status=string(r.encerramento),total_exato=fracao(superior),limite_exato=fracao(inferior),
                    segundos,r.nos,r.avaliacoes,r.cortes_parciais,r.cortes_alpha,
                    cortes_alpha_fracionarios=count(e -> e.evento==:alpha_fracionario,r.rastro),
                    r.calculos_alpha,r.estados_alpha,r.segundos_alpha)
                push!(linhas,linha)
                registrar_linha(joinpath(saida,"medicoes.csv"),linha)
            end
            if k%length(configs)==0
                println("Rodada $rodada: concluida ",i.nome)
                flush(stdout)
            end
        end
    end
    escrever_csv(joinpath(saida,"resumo.csv"),resumir_alpha(linhas))
    metadados = Dict("inicio_utc"=>inicio,"fim_utc"=>utc(),"julia"=>string(VERSION),"jump"=>string(pkgversion(JuMP)),
        "gurobi"=>versao,"gurobi_jl"=>string(pkgversion(Gurobi)),"cpu"=>first(Sys.cpu_info()).model,
        "threads"=>1,"prazo_segundos"=>PRAZO_ALPHA,"rodadas"=>RODADAS_ALPHA,"casos"=>length(casos),
        "execucoes"=>length(linhas),"blocos"=>collect(BLOCOS_ALPHA),"sementes"=>collect(SEMENTES),
        "configuracoes"=>collect(CONFIGS_ALPHA),"referencias_n12"=>length(referencias)-24,
        "resumo"=>"Mediana da soma dos casos de cada rodada para cada tamanho e variante. O bloco 0 mantem apenas os cortes parciais antigos.")
    open(joinpath(saida,"metadados.toml"),"w") do io
        TOML.print(io,metadados;sorted=true)
    end
    println("Resultados em ",saida)
end

if abspath(PROGRAM_FILE)==abspath(@__FILE__)
    length(ARGS)==1 || error("Uso: comparar_limitante_alpha.jl rotulo")
    comparar_alpha(only(ARGS))
end

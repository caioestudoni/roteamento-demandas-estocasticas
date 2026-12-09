include("apoio.jl")
include(joinpath(RAIZ, "testes", "casos_controle.jl"))
include(joinpath(RAIZ, "testes", "casos_comparadores.jl"))

function executar()
    arquivo = joinpath(RAIZ,"data","casos_AB.toml")
    rotulo = "politicas_"*Dates.format(now(UTC),"yyyymmdd_HHMMSS")*"UTC"
    for arg in ARGS
        if startswith(arg,"--dados=")
            arquivo = abspath(split(arg,"=";limit=2)[2])
        elseif startswith(arg,"--rotulo=")
            rotulo = split(arg,"=";limit=2)[2]
        else
            error("Argumento desconhecido: $arg")
        end
    end
    instancias = carregar_instancias(arquivo)
    cs = configuracoes()
    saida = criar_saida(rotulo)
    cp(arquivo, joinpath(saida, "dados_utilizados.toml"))
    meta = Dict{String,Any}(
        "inicio_utc" => utc(), "julia" => string(VERSION),
        "configuracoes" => length(instancias) * length(cs),
        "status" => "iniciada")
    try
        controles = NamedTuple[]
        for caso in [casos_controle();casos_comparadores()]
            a = avaliar_orientacao(caso.instancia,caso.rota,caso.politica).metricas
            b = enumerar_cenarios(caso.instancia,caso.rota,caso.politica).metricas
            a == b == caso.esperado || error("Falha de referencia manual: $(caso.nome)")
            push!(controles,(caso=caso.nome,custo_exato=fracao(a.custo),BF_exato=fracao(a.bf),
                RT_exato=fracao(a.rt),PR_exato=fracao(a.pr),coincidencia_exata=true))
        end
        escrever_csv(joinpath(saida,"validacao_manual.csv"),controles)
        meta["controles_manuais"] = length(controles)

        resumo = NamedTuple[]
        for i in instancias, c in cs
            inicio = time_ns()
            busca = enumerar_rotas(i,c.politica;validar_cenarios=true)
            segundos = (time_ns()-inicio)/1e9
            e = busca.melhor
            bf_otimos = Rational{BigInt}[]
            ciclos_otimos = 0
            for x in busca.resultados
                x.total == e.total && (ciclos_otimos += 1)
                orientacoes = length(x.rota)==3 ? (x.direta,) : (x.direta,x.inversa)
                for orientacao in orientacoes
                    x.planejado+orientacao.metricas.custo == e.total && push!(bf_otimos,orientacao.metricas.bf)
                end
            end
            penalidade = i.b*e.metricas.bf
            cenarios = prod(length(d.valores) for d in i.demandas[2:end])
            push!(resumo,(instancia=i.nome,clientes=length(i.demandas)-1,Q=i.Q,
                demanda_media=demanda_media(i,e.rota),b=i.b,politica=c.nome,chave=c.chave,
                theta_inferior=c.inferior,theta_superior=c.superior,theta_risco=c.theta_risco,
                rota_otima=join(e.rota,"-"),planejado=e.planejado,recurso=e.metricas.custo,
                total=e.total,total_exato=fracao(e.total),recurso_exato=fracao(e.metricas.custo),
                custo_viagem_esperado=e.total-penalidade,custo_penalidade_esperado=penalidade,
                BF=e.metricas.bf,RT=e.metricas.rt,PR=e.metricas.pr,
                BF_exato=fracao(e.metricas.bf),RT_exato=fracao(e.metricas.rt),PR_exato=fracao(e.metricas.pr),
                ciclos_otimos=ciclos_otimos,orientacoes_otimas=length(bf_otimos),
                BF_minimo_em_otimos=minimum(bf_otimos),BF_maximo_em_otimos=maximum(bf_otimos),
                ciclos=busca.ciclos,orientacoes=busca.orientacoes,cenarios_por_orientacao=cenarios,
                validacao_todas_orientacoes=true,segundos_busca_com_validacao=segundos))
            @printf("%s | %s | %d ciclos / %d orientacoes | total %.8f | validacao exata OK\n",
                i.nome,c.chave,busca.ciclos,busca.orientacoes,Float64(e.total))
            flush(stdout)
        end
        escrever_csv(joinpath(saida,"resumo_politicas.csv"),resumo)
        meta["ciclos_avaliados"] = sum(x.ciclos for x in resumo)
        meta["orientacoes_avaliadas"] = sum(x.orientacoes for x in resumo)
        meta["execucoes_cenarios"] = sum(x.orientacoes*x.cenarios_por_orientacao for x in resumo)
        meta["status"] = "concluida"
    catch err
        meta["status"] = "falha"
        meta["erro"] = sprint(showerror,err)
        rethrow()
    finally
        meta["finalizada_em_utc"] = utc()
        open(joinpath(saida,"metadados.toml"),"w") do io
            TOML.print(io,meta;sorted=true)
        end
    end
    println("Resultados preservados em: ",saida)
end

abspath(PROGRAM_FILE) == abspath(@__FILE__) && executar()

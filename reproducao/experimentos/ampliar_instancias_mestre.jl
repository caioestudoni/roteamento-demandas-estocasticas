using Random, JuMP, Gurobi
include("apoio.jl")
include(joinpath(@__DIR__,"..","src","MestrePequeno.jl"))
using .MestrePequeno

const SEMENTES = (811,823,827)
const PRAZO_10 = 30.0

function gerar_instancias(tamanhos=(8,10))
    instancias = Dict{String,Any}[]
    for semente in SEMENTES
        rng = MersenneTwister(semente)
        coordenadas = [[12,12]]
        demandas = Dict{String,Any}[]
        medias = Rational{Int}[]
        for vertice in 2:maximum(tamanhos)+1
            coordenada = [rand(rng,1:24),rand(rng,1:24)]
            while coordenada in coordenadas
                coordenada = [rand(rng,1:24),rand(rng,1:24)]
            end
            push!(coordenadas,coordenada)
            baixo = rand(rng,1:3)
            alto = baixo+rand(rng,2:4)
            p = rand(rng,(1//4,1//3,1//2,2//3,3//4))
            push!(demandas,Dict("vertice"=>vertice,"valores"=>[baixo,alto],
                                "probabilidades"=>fracao.([1-p,p])))
            push!(medias,baixo*(1-p)+alto*p)
        end
        for n in tamanhos
            Q = ceil(Int,(12//11)*sum(medias[1:n]))
            push!(instancias,Dict("nome"=>"n$(n)_semente_$(semente)","semente"=>semente,"Q"=>Q,
                                 "coordenadas"=>coordenadas[1:n+1],"demandas"=>demandas[1:n]))
        end
    end
    Dict("instancias"=>instancias)
end

function linha_resultado(i,c,m,tm,enumeracao,te,primeiro)
    e = m.melhor
    gap_absoluto = e.total-m.limite_inferior
    gap_relativo = gap_absoluto == 0 ? 0 : 100*gap_absoluto/abs(e.total)
    return (instancia=i.nome,clientes=length(i.demandas)-1,politica=c.nome,configuracao=c.chave,
            theta_inferior=c.inferior,theta_superior=c.superior,theta_risco=c.theta_risco,
            primeiro,segundos_mestre=tm,segundos_enumeracao=te,
            ciclos_mestre=m.avaliacoes,ciclos_enumeracao=isnothing(enumeracao) ? "" : enumeracao.ciclos,
            resolucoes_mestre=m.resolucoes,cortes_conectividade=m.cortes_conectividade,
            cortes_exclusao=m.cortes_exclusao,status=string(m.encerramento),otimo_certificado=gap_absoluto==0,
            total=e.total,total_exato=fracao(e.total),limite_inferior=m.limite_inferior,
            limite_inferior_exato=fracao(m.limite_inferior),gap_absoluto_exato=fracao(gap_absoluto),
            gap_percentual=gap_relativo,rota=join(e.rota,"-"),planejado=e.planejado,
            recurso_exato=fracao(e.metricas.custo),BF=e.metricas.bf,RT=e.metricas.rt,PR=e.metricas.pr,
            BF_exato=fracao(e.metricas.bf),RT_exato=fracao(e.metricas.rt),PR_exato=fracao(e.metricas.pr),
            total_enumeracao_exato=isnothing(enumeracao) ? "" : fracao(enumeracao.melhor.total))
end

function executar_ampliacao(rotulo)
    Threads.nthreads() > 1 || error("Use pelo menos duas threads. No relatório, foram usadas seis.")
    saida = criar_saida(rotulo)
    dados = joinpath(saida,"dados_utilizados.toml")
    open(dados,"w") do io
        TOML.print(io,gerar_instancias();sorted=true)
    end
    instancias = carregar_instancias(dados)
    configs = configuracoes()
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    meta = Dict{String,Any}("status"=>"iniciada","inicio_utc"=>utc(),"sementes"=>collect(SEMENTES),
        "limite_segundos_n10"=>PRAZO_10,"configuracoes_por_instancia"=>length(configs),
        "origem"=>"Dados sinteticos, pares n8/n10 com oito clientes em comum para cada semente",
        "ordem_n8"=>"Alternada por instancia e configuracao. GC fora da medicao antes de cada par.",
        "tempo"=>"Uma medicao de parede por configuracao. Enumeracao paralela por primeiro cliente. Mestre sequencial. Aquecimento em n4.",
        "julia"=>string(VERSION),"jump"=>string(pkgversion(JuMP)),"gurobi_jl"=>string(pkgversion(Gurobi)),
        "gurobi"=>JuMP.MOI.get(optimizer(),JuMP.MOI.SolverVersion()),
        "threads_enumeracao"=>Threads.nthreads(),"threads_solver"=>1,
        "cpu"=>first(Sys.cpu_info()).model,"sistema"=>string(Sys.KERNEL),"mip_gap"=>0.0,"mip_gap_abs"=>0.0,
        "configuracoes_total"=>length(instancias)*length(configs))
    try
        i = first(carregar_instancias(joinpath(RAIZ,"data","casos_AB.toml")))
        for c in configs[1:4]
            cronometrar_busca(() -> resolver_mestre(i,c.politica;optimizer))
            cronometrar_busca(() -> resolver_mestre(i,c.politica;optimizer,limite_segundos=PRAZO_10))
            serial = enumerar_rotas(i,c.politica)
            paralelo = enumerar_rotas(i,c.politica;paralelo=true)
            serial == paralelo || error("A enumeracao paralela divergiu para $(c.chave)")
        end
        println("Aquecimento concluido; iniciando n=8")
        flush(stdout)
        for (j,i) in enumerate(filter(x -> length(x.demandas)==9,instancias)), (k,c) in enumerate(configs)
            GC.gc()
            if isodd(j+k)
                m,tm = cronometrar_busca(() -> resolver_mestre(i,c.politica;optimizer))
                e,te = cronometrar_busca(() -> enumerar_rotas(i,c.politica;paralelo=true))
                primeiro = "mestre"
            else
                e,te = cronometrar_busca(() -> enumerar_rotas(i,c.politica;paralelo=true))
                m,tm = cronometrar_busca(() -> resolver_mestre(i,c.politica;optimizer))
                primeiro = "enumeracao"
            end
            m.limite_inferior == m.melhor.total == e.melhor.total || error("Divergencia em $(i.nome)/$(c.chave)")
            registrar_linha(joinpath(saida,"comparacao_n8.csv"),linha_resultado(i,c,m,tm,e,te,primeiro))
            @printf("%s %s: %.2f s mestre, %.2f s forca bruta, otimos iguais\n",i.nome,c.chave,tm,te)
            flush(stdout)
        end
        for i in filter(x -> length(x.demandas)==11,instancias), c in configs
            GC.gc()
            m,tm = cronometrar_busca(() -> resolver_mestre(i,c.politica;optimizer,limite_segundos=PRAZO_10))
            m.limite_inferior <= m.melhor.total || error("Limites invertidos em $(i.nome)/$(c.chave)")
            linha = linha_resultado(i,c,m,tm,nothing,"","mestre")
            registrar_linha(joinpath(saida,"mestre_n10.csv"),linha)
            @printf("%s %s: %.2f s, %s, gap %.3f%%\n",i.nome,c.chave,tm,linha.status,linha.gap_percentual)
            flush(stdout)
        end
        meta["status"] = "concluida"
    catch err
        meta["status"] = "falha"
        meta["erro"] = sprint(showerror,err)
        rethrow()
    finally
        meta["fim_utc"] = utc()
        open(joinpath(saida,"metadados.toml"),"w") do io
            TOML.print(io,meta;sorted=true)
        end
    end
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    length(ARGS)==1 || error("Uso: ampliar_instancias_mestre.jl rotulo")
    executar_ampliacao(only(ARGS))
end

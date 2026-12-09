using JuMP, Gurobi
include("apoio.jl")
include(joinpath(@__DIR__,"..","src","MestrePequeno.jl"))
using .MestrePequeno

function validar_mestre(rotulo)
    saida = criar_saida(rotulo)
    inicio = utc()
    arquivo = joinpath(RAIZ,"data","casos_AB.toml")
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    solver = JuMP.MOI.get(optimizer(),JuMP.MOI.SolverVersion())
    resumo, passos = NamedTuple[], NamedTuple[]
    conexoes(s) = join((join(g,"-") for g in s),";")
    for i in carregar_instancias(arquivo), cfg in configuracoes()
        m = resolver_mestre(i,cfg.politica;optimizer)
        e = enumerar_rotas(i,cfg.politica)
        m.melhor.total == e.melhor.total || error("Divergencia: $(i.nome), $(cfg.chave)")
        push!(resumo,(instancia=i.nome,configuracao=cfg.chave,politica=cfg.nome,
            theta_inferior=cfg.inferior,theta_superior=cfg.superior,theta_risco=cfg.theta_risco,
            rota_mestre=join(m.melhor.rota,"-"),rota_enumeracao=join(e.melhor.rota,"-"),
            total_mestre_exato=fracao(m.melhor.total),total_enumeracao_exato=fracao(e.melhor.total),
            piso=m.piso,resolucoes=m.resolucoes,avaliacoes_mestre=m.avaliacoes,
            avaliacoes_enumeracao=e.ciclos,cortes_conectividade=m.cortes_conectividade,
            cortes_exclusao=m.cortes_exclusao,encerramento=m.encerramento))
        for (j,s) in enumerate(m.rastro)
            push!(passos,(instancia=i.nome,configuracao=cfg.chave,passo=j,evento=s.evento,
                limite=isnothing(s.limite) ? "" : s.limite,
                rota=isnothing(s.rota) ? "" : join(s.rota,"-"),
                avaliado=isnothing(s.avaliado) ? "" : fracao(s.avaliado),
                incumbente=isnothing(s.incumbente) ? "" : fracao(s.incumbente),
                subciclos=conexoes(s.subciclos)))
        end
    end
    escrever_csv(joinpath(saida,"comparacao_exata.csv"),resumo)
    escrever_csv(joinpath(saida,"passos_mestre.csv"),passos)
    meta = Dict("julia"=>string(VERSION),"jump"=>string(pkgversion(JuMP)),
        "gurobi_jl"=>string(pkgversion(Gurobi)),"gurobi"=>solver,
        "threads"=>1,"mip_gap"=>0.0,"mip_gap_abs"=>0.0,"dual_reductions"=>0,
        "sistema"=>string(Sys.KERNEL),"arquitetura"=>string(Sys.ARCH),
        "origem"=>"Tres instancias sinteticas fixas do projeto. Um veiculo.",
        "escopo"=>"Comparar custos exatos com enumeracao. Sem medicao de tempo.",
        "inicio_utc"=>inicio,"fim_utc"=>utc(),"configuracoes"=>length(resumo))
    open(joinpath(saida,"metadados.toml"),"w") do io
        TOML.print(io,meta;sorted=true)
    end
    println(length(resumo)," configuracoes com otimos coincidentes")
    println("Ciclos avaliados: mestre=",sum(x.avaliacoes_mestre for x in resumo),
            ", enumeracao=",sum(x.avaliacoes_enumeracao for x in resumo))
    println("Resolucoes do mestre: ",sum(x.resolucoes for x in resumo),
            "; cortes de conectividade: ",sum(x.cortes_conectividade for x in resumo))
    println("Resultados em ",saida)
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    length(ARGS) <= 1 || error("Uso: validar_mestre_pequeno.jl [rotulo]")
    validar_mestre(isempty(ARGS) ? "mestre_" * Dates.format(now(UTC), "yyyymmdd_HHMMSS") * "UTC" : only(ARGS))
end

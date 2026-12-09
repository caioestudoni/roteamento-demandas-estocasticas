using JuMP, Gurobi
include("apoio.jl")
include(joinpath(@__DIR__,"..","src","MestrePequeno.jl"))
include(joinpath(@__DIR__,"..","src","IntegerLShaped.jl"))
using .IntegerLShaped

const PEQUENO = "resultados/mestre_pequeno/comparacao_exata.csv"
const AMPLIADO = "resultados/ampliacao"
const DADOS_AMPLIADOS = "$AMPLIADO/dados_utilizados.toml"
const PRAZO = 30.0

function ler_referencia(arquivo,chave)
    cabecalho, linhas = Iterators.peel(eachline(joinpath(RAIZ,arquivo)))
    nomes = split(cabecalho,',')
    i = findfirst(==("instancia"),nomes)
    c = findfirst(==("configuracao"),nomes)
    z = findfirst(==(chave),nomes)
    return map(collect(linhas)) do linha
        valores = split(linha,',')
        return (instancia=valores[i],configuracao=valores[c],total=racional(valores[z]))
    end
end

function validar_integer_l_shaped(rotulo)
    saida = criar_saida(rotulo)
    inicio = utc()
    instancias = Dict(i.nome=>i for i in [carregar_instancias(joinpath(RAIZ,"data","casos_AB.toml"));
                                         carregar_instancias(joinpath(RAIZ,DADOS_AMPLIADOS))])
    politicas = Dict(c.chave=>c.politica for c in configuracoes())
    referencias = [ler_referencia(PEQUENO,"total_enumeracao_exato");
                   ler_referencia("$AMPLIADO/comparacao_n8.csv","total_enumeracao_exato");
                   ler_referencia("$AMPLIADO/mestre_n10.csv","total_exato")]
    length(referencias)==108 && allunique((r.instancia,r.configuracao) for r in referencias) ||
        error("Cobertura incorreta nas referencias")
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    versao = MOI.get(optimizer(),MOI.SolverVersion())
    pequena = instancias["quatro_clientes"]
    for (_,p) in politicas, parciais in (false,true)
        resolver_integer_l_shaped(pequena,p;optimizer,limite_segundos=PRAZO,limitantes_parciais=parciais)
    end

    resumo, eventos = NamedTuple[],NamedTuple[]
    for (k,ref) in enumerate(referencias)
        i = instancias[ref.instancia]
        p = politicas[ref.configuracao]
        for parciais in (isodd(k),iseven(k))
            comeco = time_ns()
            r = resolver_integer_l_shaped(i,p;optimizer,limite_segundos=PRAZO,limitantes_parciais=parciais)
            segundos = (time_ns()-comeco)/1e9
            r.limite_inferior <= ref.total <= r.melhor.total || error("Intervalo invalido em $ref")
            exata = enumerar_cenarios(i,r.melhor.rota,p).metricas
            exata == r.melhor.metricas || error("Metrica divergente por cenarios em $ref")
            tr = r.melhor
            push!(resumo,(instancia=ref.instancia,clientes=length(i.demandas)-1,configuracao=ref.configuracao,
                parciais,status=r.encerramento,total_referencia=fracao(ref.total),
                total_exato=fracao(tr.total),limite_exato=fracao(r.limite_inferior),
                rota=join(tr.rota,"-"),BF_exato=fracao(tr.metricas.bf),RT_exato=fracao(tr.metricas.rt),
                PR_exato=fracao(tr.metricas.pr),resolucoes=r.resolucoes,avaliacoes=r.avaliacoes,
                r.cortes_conectividade,r.cortes_exclusao,r.cortes_parciais,r.cortes_incumbente,r.nos,segundos))
            for (passo,ev) in enumerate(r.rastro)
                push!(eventos,(instancia=ref.instancia,configuracao=ref.configuracao,parciais,passo,
                    ev.evento,rota=isnothing(ev.rota) ? "" : join(ev.rota,"-"),ev.theta,
                    recurso=isnothing(ev.recurso) ? "" : fracao(ev.recurso),
                    piso_parcial=isnothing(ev.piso_parcial) ? "" : fracao(ev.piso_parcial),
                    rota_alternativa=isnothing(ev.alternativa) ? "" : join(ev.alternativa,"-"),
                    arestas_fixas=isnothing(ev.fixas) ? "" : join(("$a-$b" for (a,b) in ev.fixas)," "),
                    incumbente=fracao(ev.incumbente)))
            end
        end
        if k%36==0
            println("$k de ",length(referencias)," configuracoes conferidas nas duas variantes")
            flush(stdout)
        end
    end
    escrever_csv(joinpath(saida,"validacao.csv"),resumo)
    escrever_csv(joinpath(saida,"eventos.csv"),eventos)
    meta = Dict("julia"=>string(VERSION),"jump"=>string(pkgversion(JuMP)),
                "gurobi_jl"=>string(pkgversion(Gurobi)),"gurobi"=>versao,"threads_solver"=>1,
                "sistema"=>string(Sys.KERNEL),"cpu"=>first(Sys.cpu_info()).model,
                "prazo_segundos"=>PRAZO,"inicio_utc"=>inicio,"fim_utc"=>utc(),"configuracoes"=>length(referencias),
                "execucoes"=>length(resumo),"tempo"=>"Uma medição por variante e configuração, em ordem alternada. Conferência por cenários fora do tempo.")
    open(joinpath(saida,"metadados.toml"),"w") do io
        TOML.print(io,meta;sorted=true)
    end
    println("Resultados preservados em ",saida)
end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    length(ARGS) == 1 || error("Uso: validar_integer_l_shaped.jl rotulo")
    validar_integer_l_shaped(only(ARGS))
end

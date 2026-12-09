module MestrePequeno

using JuMP, Gurobi
using ..ProjetoOI: Instancia, PoliticaRecurso, demanda_media, avaliar_rota

export resolver_mestre, piso_recurso

"Piso global por rota: no maximo um desvio RT/PR por trecho entre clientes."
function piso_recurso(i::Instancia)
    n = length(i.demandas)
    menor_desvio = minimum((big(i.c[a,1])+i.c[1,b]-i.c[a,b]
                             for a in 2:n for b in a+1:n); init=big(0))
    (n-2)*menor_desvio
end

function componentes(vizinhos)
    visitados = falses(length(vizinhos))
    grupos = Vector{Int}[]
    for origem in eachindex(vizinhos)
        visitados[origem] && continue
        grupo = [origem]
        visitados[origem] = true
        k = 1
        while k <= length(grupo)
            for v in vizinhos[grupo[k]]
                if !visitados[v]
                    push!(grupo,v)
                    visitados[v] = true
                end
            end
            k += 1
        end
        push!(grupos,sort!(grupo))
    end
    grupos
end

function extrair_rota(vizinhos)
    rota = [1]
    anterior, atual = 1, minimum(vizinhos[1])
    while atual != 1
        push!(rota,atual)
        a,b = vizinhos[atual]
        anterior, atual = atual, a == anterior ? b : a
    end
    length(rota) == length(vizinhos) || error("Ciclo conectado de comprimento inesperado")
    push!(rota,1)
end

function limite_por_graus(i, piso)
    soma = sum(sum(partialsort!([big(i.c[a,b]) for b in axes(i.c,2) if a != b],1:2))
               for a in axes(i.c,1))
    cld(soma,2)+piso
end

"Mestre de um veiculo. O prazo opcional abrange a busca inteira, com a tolerancia do solver."
function resolver_mestre(i::Instancia, politica::PoliticaRecurso;
                         optimizer=Gurobi.Optimizer, limite_segundos::Union{Nothing,Real}=nothing)
    inicio = time_ns()
    if !isnothing(limite_segundos) && !(isfinite(limite_segundos) && limite_segundos >= 0)
        throw(ArgumentError("Limite de tempo deve ser finito e nao negativo"))
    end
    n = length(i.demandas)
    ordem_base = [collect(1:n);1]
    demanda_media(i,ordem_base) <= i.Q ||
        throw(ArgumentError("Demanda total esperada excede a capacidade de um veiculo"))

    piso = piso_recurso(i)
    n*big(maximum(i.c))+abs(piso) <= big(2)^53 ||
        throw(ArgumentError("Custos fora da faixa inteira representavel no mestre"))
    if n == 2
        melhor = avaliar_rota(i,ordem_base,politica)
        return (;melhor,piso,limite_inferior=melhor.total,encerramento=:rota_unitaria,resolucoes=0,avaliacoes=1,
                cortes_conectividade=0,cortes_exclusao=0,rastro=NamedTuple[])
    end

    arestas = [(a,b) for a in 1:n for b in a+1:n]
    custos = [i.c[a,b] for (a,b) in arestas]
    modelo = Model(optimizer)
    set_silent(modelo)
    set_optimizer_attribute(modelo,"Threads",1)
    set_optimizer_attribute(modelo,"MIPGap",0.0)
    set_optimizer_attribute(modelo,"MIPGapAbs",0.0)
    set_optimizer_attribute(modelo,"DualReductions",0)
    @variable(modelo,x[eachindex(arestas)],Bin)
    @constraint(modelo,[v in 1:n],sum(x[k] for k in eachindex(arestas) if v in arestas[k]) == 2)
    @objective(modelo,Min,sum(custos[k]*x[k] for k in eachindex(arestas))+Int(piso))

    melhor = nothing
    resolucoes = avaliacoes = cortes_conectividade = cortes_exclusao = 0
    rastro = NamedTuple[]
    limite_aberto = limite_por_graus(i,piso)
    while true
        if !isnothing(limite_segundos)
            restante = limite_segundos-(time_ns()-inicio)/1e9
            restante <= 0 && break
            set_time_limit_sec(modelo,restante)
        end
        optimize!(modelo)
        resolucoes += 1
        status = termination_status(modelo)
        if status == MOI.INFEASIBLE
            isnothing(melhor) && error("Mestre inviavel antes de avaliar uma rota")
            push!(rastro,(evento=:esgotado,limite=nothing,rota=nothing,avaliado=nothing,
                          incumbente=melhor.total,subciclos=Vector{Int}[]))
            return (;melhor,piso,limite_inferior=melhor.total,encerramento=:esgotado,resolucoes,avaliacoes,
                    cortes_conectividade,cortes_exclusao,rastro)
        end
        status == MOI.TIME_LIMIT && !isnothing(limite_segundos) && break
        status == MOI.OPTIMAL && primal_status(modelo) == MOI.FEASIBLE_POINT ||
            error("Mestre sem otimo certificado pelo solver: $status")

        valores = value.(x)
        escolhidas = findall(>(0.5),valores)
        vizinhos = [Int[] for _ in 1:n]
        for k in escolhidas
            a,b = arestas[k]
            push!(vizinhos[a],b)
            push!(vizinhos[b],a)
        end
        all(v -> length(v)==2,vizinhos) || error("Solucao arredondada viola graus")
        limite = sum(custos[escolhidas])+piso
        alvo = Float64(limite)
        isapprox(objective_value(modelo),alvo; atol=1e-5,rtol=0) &&
            isapprox(objective_bound(modelo),alvo; atol=1e-5,rtol=0) ||
            error("Valor inteiro reconstruido diverge dos limites do solver")
        limite_aberto = max(limite_aberto,limite)
        if !isnothing(melhor) && limite >= melhor.total
            push!(rastro,(evento=:limite,limite,rota=nothing,avaliado=nothing,
                          incumbente=melhor.total,subciclos=Vector{Int}[]))
            return (;melhor,piso,limite_inferior=melhor.total,encerramento=:limite,resolucoes,avaliacoes,
                    cortes_conectividade,cortes_exclusao,rastro)
        end

        grupos = componentes(vizinhos)
        if length(grupos) > 1
            fora_deposito = grupos[2:end]
            for grupo in fora_deposito
                @constraint(modelo,sum(x[k] for (k,(a,b)) in enumerate(arestas)
                                       if a in grupo && b in grupo) <= length(grupo)-1)
                cortes_conectividade += 1
            end
            push!(rastro,(evento=:subciclos,limite,rota=nothing,avaliado=nothing,
                          incumbente=isnothing(melhor) ? nothing : melhor.total,subciclos=fora_deposito))
            continue
        end

        rota = extrair_rota(vizinhos)
        avaliada = avaliar_rota(i,rota,politica)
        avaliacoes += 1
        avaliada.planejado == limite-piso && avaliada.metricas.custo >= piso ||
            error("Avaliacao de rota inconsistente com o mestre")
        if isnothing(melhor) || avaliada.total < melhor.total
            melhor = avaliada
        end
        push!(rastro,(evento=:avaliacao,limite,rota=avaliada.rota,avaliado=avaliada.total,
                      incumbente=melhor.total,subciclos=Vector{Int}[]))
        @constraint(modelo,sum(x[escolhidas]) <= n-1)
        cortes_exclusao += 1
    end
    if isnothing(melhor)
        melhor = avaliar_rota(i,ordem_base,politica)
        avaliacoes += 1
    end
    limite_inferior = min(melhor.total,limite_aberto)
    encerramento = limite_inferior == melhor.total ? :limite : :tempo
    push!(rastro,(evento=:tempo,limite=limite_inferior,rota=melhor.rota,avaliado=nothing,
                  incumbente=melhor.total,subciclos=Vector{Int}[]))
    return (;melhor,piso,limite_inferior,encerramento,resolucoes,avaliacoes,
            cortes_conectividade,cortes_exclusao,rastro)
end

end

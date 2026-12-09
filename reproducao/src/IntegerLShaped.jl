module IntegerLShaped

using JuMP, Gurobi
import ..ProjetoOI
using ..ProjetoOI: Instancia, PoliticaRecurso, Fracao, demanda_media, avaliar_rota
using ..MestrePequeno: piso_recurso, limite_por_graus, componentes, extrair_rota
include("LimitanteAlpha.jl")
using .LimitanteAlpha: piso_alpha

export resolver_integer_l_shaped
function escala_custos(i::Instancia)
    escala = denominator(i.b) * prod(foldl(lcm,denominator.(d.probabilidades)) for d in i.demandas)
    n = length(i.demandas)
    maior = big(maximum(i.c))
    escala * n * (1+3*maior+i.b) <= 10^12 ||
        throw(ArgumentError("Escala dos custos fora da faixa numerica do Integer L-Shaped"))
    return Int(escala)
end

arco(a,b) = minmax(a,b)
ciclo_indices(r, indice) = sort!([indice[arco(a,b)] for (a,b) in zip(r,r[2:end])])

function bloco_de_dois(rota, indice)
    alternativa = copy(rota)
    alternativa[2],alternativa[3] = alternativa[3],alternativa[2]
    fixas = intersect(ciclo_indices(rota,indice),ciclo_indices(alternativa,indice))
    return (;rota,alternativa,fixas)
end

function vizinhanca(n,arestas,escolhidas)
    vizinhos = [Int[] for _ in 1:n]
    for k in escolhidas
        a,b = arestas[k]
        push!(vizinhos[a],b)
        push!(vizinhos[b],a)
    end
    return vizinhos
end
function bloco_fracionario(n,arestas,indice,valores)
    fixas = findall(>(1-1e-8),valores)
    length(fixas)==n-2 || return nothing
    vizinhos = vizinhanca(n,arestas,fixas)
    all(v -> 1<=length(v)<=2,vizinhos) || return nothing
    grupos = componentes(vizinhos)
    length(grupos)==2 && length(grupos[2])==2 || return nothing
    extremos = filter(v -> length(vizinhos[v])==1,grupos[1])
    length(extremos)==2 || return nothing
    a,b = extremos
    u,v = grupos[2]
    direta = [fixas;indice[arco(a,u)];indice[arco(b,v)]]
    inversa = [fixas;indice[arco(a,v)];indice[arco(b,u)]]
    rota = extrair_rota(vizinhanca(n,arestas,direta))
    alternativa = extrair_rota(vizinhanca(n,arestas,inversa))
    return (;rota,alternativa,fixas)
end

function construir_bloco_alpha(prefixo,abertos,sufixo,indice)
    a,b = [1;prefixo],[sufixo;1]
    fixas = sort!([indice[arco(u,v)] for cadeia in (a,b) for (u,v) in zip(cadeia,cadeia[2:end])])
    return (;prefixo,abertos,sufixo,fixas,rota=[a;abertos;b],alternativa=nothing)
end

function bloco_alpha_inteiro(rota,indice,tamanho)
    return construir_bloco_alpha(rota[2:2],rota[3:tamanho+2],rota[tamanho+3:end-1],indice)
end

function bloco_alpha_fracionario(n,arestas,indice,valores,tamanho)
    vizinhos = vizinhanca(n,arestas,findall(>(1-1e-8),valores))
    cadeia = first(componentes(vizinhos))
    length(cadeia)==n-tamanho && all(v -> 1<=length(vizinhos[v])<=2,cadeia) || return nothing
    pontas = filter(v -> length(vizinhos[v])==1,cadeia)
    length(pontas)==2 || return nothing
    caminho = [first(pontas)]
    anterior = 0
    while last(caminho) != last(pontas)
        atual = last(caminho)
        push!(caminho,only(v for v in vizinhos[atual] if v != anterior))
        anterior = atual
    end
    k = findfirst(==(1),caminho)
    return construir_bloco_alpha(reverse(caminho[1:k-1]),setdiff(2:n,cadeia),reverse(caminho[k+1:end]),indice)
end

"Integer L-Shaped para um veiculo com cortes na mesma arvore do Gurobi."
function resolver_integer_l_shaped(i::Instancia, politica::PoliticaRecurso;
        optimizer=Gurobi.Optimizer, limite_segundos::Union{Nothing,Real}=nothing,
        limitantes_parciais::Bool=true,tamanho_bloco_alpha::Int=0)
    inicio = time_ns()
    if !isnothing(limite_segundos) && !(isfinite(limite_segundos) && limite_segundos >= 0)
        throw(ArgumentError("Limite de tempo deve ser finito e nao negativo"))
    end
    (tamanho_bloco_alpha==0 || tamanho_bloco_alpha>=3) || throw(ArgumentError("Bloco alfa deve ter pelo menos tres clientes"))
    n = length(i.demandas)
    usar_alpha = 3<=tamanho_bloco_alpha<=n-3
    rota_base = [collect(1:n);1]
    demanda_media(i,rota_base) <= i.Q || throw(ArgumentError("Demanda esperada excede a capacidade"))
    escala = escala_custos(i)
    piso = piso_recurso(i)
    melhor = avaliar_rota(i,rota_base,politica)
    rastro = NamedTuple[]
    contagens = (resolucoes=0,avaliacoes=1,cortes_conectividade=0,cortes_exclusao=0,
                 cortes_parciais=0,cortes_alpha=0,calculos_alpha=0,estados_alpha=0,
                 segundos_alpha=0.0,cortes_incumbente=0,nos=0)
    if n == 2
        return (;melhor,piso,limite_inferior=melhor.total,encerramento=:rota_unitaria,
                contagens...,rastro)
    end

    custos_escalados(a) = Int(escala*a)
    piso_escalado = custos_escalados(piso)
    arestas = [(a,b) for a in 1:n for b in a+1:n]
    indice = Dict(e=>k for (k,e) in enumerate(arestas))
    custos = [custos_escalados(i.c[a,b]) for (a,b) in arestas]
    avaliadas = Dict{Tuple{Vararg{Int}},NamedTuple}(Tuple(ciclo_indices(rota_base,indice))=>melhor)

    modelo = direct_model(optimizer())
    set_silent(modelo)
    set_optimizer_attribute(modelo,"Threads",1)
    set_optimizer_attribute(modelo,"LazyConstraints",1)
    set_optimizer_attribute(modelo,"DualReductions",0)
    set_optimizer_attribute(modelo,"IntFeasTol",1e-9)
    set_optimizer_attribute(modelo,"FeasibilityTol",1e-8)
    @variable(modelo,x[eachindex(arestas)],Bin)
    @variable(modelo,theta >= piso_escalado)
    @constraint(modelo,[v in 1:n],sum(x[k] for k in eachindex(arestas) if v in arestas[k]) == 2)
    @expression(modelo,objetivo,sum(custos[k]*x[k] for k in eachindex(arestas))+theta)
    @objective(modelo,Min,objetivo)
    @constraint(modelo,objetivo <= custos_escalados(melhor.total)-1)

    cortes_conectividade = cortes_exclusao = cortes_parciais = cortes_incumbente = 0
    cortes_alpha = estados_alpha = 0
    nanos_alpha = UInt64(0)
    cache_alpha = Dict{Tuple{Vararg{Int}},Fracao}()
    function registrar!(evento,theta_atual;rota=nothing,recurso=nothing,piso_parcial=nothing,bloco=nothing)
        alternativa = isnothing(bloco) ? nothing : bloco.alternativa
        fixas = isnothing(bloco) ? nothing : arestas[bloco.fixas]
        abertos = hasproperty(bloco,:abertos) ? bloco.abertos : nothing
        push!(rastro,(;evento,rota,theta=theta_atual/escala,recurso,piso_parcial,
                      alternativa,fixas,abertos,incumbente=melhor.total))
    end

    function avaliar!(rota,escolhidas)
        r = get!(avaliadas,Tuple(escolhidas)) do
            avaliar_rota(i,rota,politica)
        end
        r.metricas.custo >= piso || error("Custo de recurso abaixo do piso global")
        if r.total < melhor.total
            melhor = r
        end
        return r
    end

    function enviar_corte_parcial!(dados,fixas,piso_parcial,valores,theta_atual)
        ganho = custos_escalados(piso_parcial)-piso_escalado
        w = 1-length(fixas)+sum(valores[k] for k in fixas)
        adicionado = ganho>0 && piso_escalado+ganho*w > theta_atual+1e-5
        if adicionado
            corte = @build_constraint(theta >= piso_escalado + ganho *
                                      (1-length(fixas)+sum(x[k] for k in fixas)))
            MOI.submit(modelo,MOI.LazyConstraint(dados),corte)
        end
        return adicionado
    end

    function separar_parcial!(dados,bloco,valores,theta_atual)
        direta = avaliar!(bloco.rota,ciclo_indices(bloco.rota,indice))
        alternativa = avaliar!(bloco.alternativa,ciclo_indices(bloco.alternativa,indice))
        piso_parcial = min(direta.metricas.custo,alternativa.metricas.custo)
        adicionado = enviar_corte_parcial!(dados,bloco.fixas,piso_parcial,valores,theta_atual)
        cortes_parciais += Int(adicionado)
        return piso_parcial,adicionado
    end

    function separar_alpha!(evento,dados,bloco,valores,theta_atual)
        piso_parcial = get!(cache_alpha,Tuple(bloco.fixas)) do
            comeco = time_ns()
            r = piso_alpha(i,politica,bloco.prefixo,bloco.abertos,bloco.sufixo)
            nanos_alpha += time_ns()-comeco
            estados_alpha += r.estados
            return r.piso
        end
        if enviar_corte_parcial!(dados,bloco.fixas,piso_parcial,valores,theta_atual)
            cortes_alpha += 1
            registrar!(evento,theta_atual;rota=bloco.rota,piso_parcial,bloco)
        end
        return
    end

    function separar!(dados,onde::Cint)
        if onde == Gurobi.GRB_CB_MIPNODE && ((limitantes_parciais && n>=4) || usar_alpha)
            status_no = Ref{Cint}()
            Gurobi.GRBcbget(dados,onde,Gurobi.GRB_CB_MIPNODE_STATUS,status_no) == 0 ||
                error("Falha ao consultar relaxacao do no")
            status_no[] == Gurobi.GRB_OPTIMAL || return
        elseif onde != Gurobi.GRB_CB_MIPSOL
            return
        end
        Gurobi.load_callback_variable_primal(dados,onde)
        valores = [callback_value(dados,z) for z in x]
        theta_atual = callback_value(dados,theta)
        if onde == Gurobi.GRB_CB_MIPNODE
            if limitantes_parciais
                bloco = bloco_fracionario(n,arestas,indice,valores)
                if !isnothing(bloco)
                    piso_parcial,adicionado = separar_parcial!(dados,bloco,valores,theta_atual)
                    if adicionado
                        registrar!(:parcial_fracionario,theta_atual;rota=bloco.rota,piso_parcial,bloco)
                    end
                end
            end
            if usar_alpha
                bloco = bloco_alpha_fracionario(n,arestas,indice,valores,tamanho_bloco_alpha)
                isnothing(bloco) || separar_alpha!(:alpha_fracionario,dados,bloco,valores,theta_atual)
            end
            return
        end

        escolhidas = findall(>(0.5),valores)
        vizinhos = vizinhanca(n,arestas,escolhidas)
        all(v -> length(v)==2,vizinhos) || error("Candidata inteira viola os graus")
        grupos = componentes(vizinhos)
        if length(grupos)>1
            for grupo in grupos[2:end]
                corte = @build_constraint(sum(x[k] for (k,(a,b)) in enumerate(arestas)
                                              if a in grupo && b in grupo) <= length(grupo)-1)
                MOI.submit(modelo,MOI.LazyConstraint(dados),corte)
                cortes_conectividade += 1
            end
            registrar!(:subciclo,theta_atual)
            return
        end

        rota = extrair_rota(vizinhos)
        avaliada = avaliar!(rota,escolhidas)
        piso_parcial = nothing
        if theta_atual < custos_escalados(avaliada.metricas.custo)-1e-5
            if limitantes_parciais && n>=4
                bloco = bloco_de_dois(rota,indice)
                piso_parcial,adicionado = separar_parcial!(dados,bloco,valores,theta_atual)
                if adicionado
                    registrar!(:parcial_inteiro,theta_atual;rota,recurso=avaliada.metricas.custo,piso_parcial,bloco)
                end
            end
            if usar_alpha
                bloco = bloco_alpha_inteiro(rota,indice,tamanho_bloco_alpha)
                separar_alpha!(:alpha_inteiro,dados,bloco,valores,theta_atual)
            end
        end
        teto = custos_escalados(melhor.total)-1
        valor_mestre = sum(custos[k]*valores[k] for k in eachindex(x))+theta_atual
        if valor_mestre > teto+1e-5
            MOI.submit(modelo,MOI.LazyConstraint(dados),@build_constraint(objetivo<=teto))
            cortes_incumbente += 1
            evento = :incumbente
        else
            MOI.submit(modelo,MOI.LazyConstraint(dados),@build_constraint(sum(x[escolhidas])<=n-1))
            cortes_exclusao += 1
            evento = :exclusao
        end
        registrar!(evento,theta_atual;rota=avaliada.rota,recurso=avaliada.metricas.custo,piso_parcial)
        return
    end

    restante = isnothing(limite_segundos) ? Inf : limite_segundos-(time_ns()-inicio)/1e9
    if restante <= 0
        limite_inferior = limite_por_graus(i,piso)//1
        encerramento = limite_inferior == melhor.total ? :otimo : :tempo
        return (;melhor,piso,limite_inferior,encerramento,contagens...,rastro)
    end
    isfinite(restante) && set_time_limit_sec(modelo,restante)
    set_attribute(modelo,Gurobi.CallbackFunction(),separar!)
    optimize!(modelo)
    status = termination_status(modelo)
    status in (MOI.INFEASIBLE,MOI.TIME_LIMIT) || error("Status inesperado do Integer L-Shaped: $status")
    limite_inferior = status==MOI.INFEASIBLE ? melhor.total : limite_por_graus(i,piso)//1
    encerramento = limite_inferior == melhor.total ? :otimo : :tempo
    return (;melhor,piso,limite_inferior,encerramento,resolucoes=1,avaliacoes=length(avaliadas),
            cortes_conectividade,cortes_exclusao,cortes_parciais,cortes_alpha,
            calculos_alpha=length(cache_alpha),estados_alpha,segundos_alpha=nanos_alpha/1e9,cortes_incumbente,
            nos=node_count(modelo),rastro)
end

end

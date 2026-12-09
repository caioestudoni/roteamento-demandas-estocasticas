using Test
include(joinpath(@__DIR__, "..", "src", "ProjetoOI.jl"))
using .ProjetoOI
include(joinpath(@__DIR__, "casos_controle.jl"))
include(joinpath(@__DIR__, "comparadores.jl"))

@testset "Avaliação de rotas e força bruta" begin
    casos = casos_controle()
    @testset "Contas manuais e execucao independente" begin
        for caso in casos
            @testset "$(caso.nome)" begin
                dp = avaliar_orientacao(caso.instancia,caso.rota,caso.politica)
                referencia = enumerar_cenarios(caso.instancia,caso.rota,caso.politica)
                @test dp.metricas == caso.esperado
                @test referencia.metricas == caso.esperado
                @test dp.metricas == referencia.metricas
                @test referencia.massa == 1
            end
        end
    end

    @testset "Duas orientacoes e custo total" begin
        caso = casos[2]
        a = avaliar_rota(caso.instancia,caso.rota,caso.politica)
        @test a.direta.metricas.custo == 5
        @test a.inversa.metricas.custo == 1
        @test a.rota == [1,3,2,1]
        @test a.planejado == 12
        @test a.total == 13
        @test a.metricas.custo == min(a.direta.metricas.custo,a.inversa.metricas.custo)
    end

    @testset "Fronteiras dos limiares e comparacao estrita" begin
        i,r = casos[2].instancia,casos[2].rota
        @test decisao_politica(i,r,2,6,Politica(1//2,9//10)).acao == :prosseguir
        @test decisao_politica(i,r,2,6,Politica(1//10,1//2)).acao == :PR
        @test decisao_politica(casos[8].instancia,r,2,6,casos[8].politica).acao == :prosseguir
        @test decisao_politica(i,r,2,0,casos[2].politica).acao == :RT
        @test decisao_politica(i,r,3,0,casos[2].politica).acao == :fim
    end

    @testset "Ramo intermediario usa soma dos clientes futuros" begin
        ds = [Demanda([0],[1]), Demanda([1,4],[9//10,1//10]),
              Demanda([2,8],[4//5,1//5]), Demanda([5],[1])]
        c = [0 3 4 4; 3 0 1 5; 4 1 0 6; 4 5 6 0]
        i = Instancia("risco_total",c,ds,10,2)
        r,p = [1,2,3,4,1],Politica(1//10,9//10)
        acao = decisao_politica(i,r,2,6,p)
        @test acao.risco == 1//5
        @test acao.risco_total == 1
        @test acao.acao == :PR
        @test avaliar_orientacao(i,r,p).metricas == enumerar_cenarios(i,r,p).metricas
    end

    @testset "Cenario com dois BF sem PR entre eles" begin
        caso = casos[9]
        s = executar_cenario(caso.instancia,caso.rota,[8,4,9],caso.politica)
        @test s.metricas.bf == 2
        @test s.metricas.pr == 0
        @test s.metricas.custo == 22
        @test s.trajeto == [1,2,3,1,3,4,1,4,1]
    end

    @testset "B contra enumeracao independente dos ciclos dirigidos" begin
        i = casos[4].instancia
        p = Politica(1//10,9//10)
        b = enumerar_rotas(i,p;validar_cenarios=true)
        custos = Rational{BigInt}[]
        for t in Iterators.product(2:4,2:4,2:4)
            allunique(t) || continue
            r = [1;collect(t);1]
            push!(custos,custo_planejado(i,r)+enumerar_cenarios(i,r,p).metricas.custo)
        end
        @test length(custos) == factorial(3)
        @test b.ciclos == factorial(3)÷2
        @test b.orientacoes == factorial(3)
        @test length(unique(Tuple(e.rota) for e in b.resultados)) == b.ciclos
        @test b.melhor.total == minimum(custos)
        @test b.melhor.total == minimum(e.total for e in b.resultados)
    end

    @testset "Grade deterministica de demandas, geometrias e limiares" begin
        for k in 2:4, variante in 1:3
            ds = [Demanda([0],[1]); [Demanda([1,3+isodd(j+variante)],[1//2,1//2]) for j in 1:k]]
            coords = vcat([[0,0]], [[2*j+variante,mod(3*j+variante,7)+1] for j in 1:k])
            Q = max(6,Int(ceil(sum(sum(v*p for (v,p) in zip(d.valores,d.probabilidades)) for d in ds))))
            i = Instancia("grade_$(k)_$(variante)",custos_euclidianos(coords),ds,Q,2)
            r = [1;collect(2:k+1);1]
            for (lo,hi) in ((1//20,19//20),(1//4,3//4),(9//20,11//20))
                p = Politica(lo,hi)
                @test avaliar_orientacao(i,r,p).metricas == enumerar_cenarios(i,r,p).metricas
                @test avaliar_orientacao(i,reverse(r),p).metricas == enumerar_cenarios(i,reverse(r),p).metricas
            end
        end
    end

    @testset "Dominio e limites explicitos" begin
        dep = Demanda([0],[1])
        @test_throws ArgumentError Demanda([1,2],[1//2,1//4])
        @test_throws ArgumentError Demanda([2,1],[1//2,1//2])
        @test_throws ArgumentError Demanda([1,1],[1//2,1//2])
        @test_throws ArgumentError Politica(1//2,1//2)
        @test_throws ArgumentError Politica(0.1,0.9)
        @test_throws ArgumentError Instancia("invalida",[0 1;1 0],[dep,Demanda([10],[1])],10,0)
        @test_throws ArgumentError avaliar_orientacao(casos[2].instancia,[1,2,2,1],casos[2].politica)
        @test_throws ArgumentError enumerar_cenarios(casos[2].instancia,casos[2].rota,casos[2].politica;max_cenarios=1)
        @test_throws ArgumentError enumerar_rotas(casos[4].instancia,casos[4].politica;max_clientes=2)
        i = Instancia("rota_unitaria",[0 7;7 0],[dep,Demanda([3,9],[1//2,1//2])],10,2)
        b = enumerar_rotas(i,Politica(1//10,9//10);validar_cenarios=true)
        @test b.ciclos == 1
        @test b.melhor.total == 14
        @test b.melhor.metricas.custo == 0
    end
end

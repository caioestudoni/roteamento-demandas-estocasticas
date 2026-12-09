using Test, Gurobi
include(joinpath(@__DIR__,"..","src","ProjetoOI.jl"))
include(joinpath(@__DIR__,"..","src","MestrePequeno.jl"))
using .ProjetoOI, .MestrePequeno

@testset "Mestre pequeno" begin
    env = Gurobi.Env(Dict{String,Any}("OutputFlag"=>0))
    optimizer = () -> Gurobi.Optimizer(env)
    dep = Demanda([0],[1])

    @testset "Subciclo desconectado e parada por limite" begin
        c = [a==b ? 0 : (a<=3)==(b<=3) ? 1 : 10 for a in 1:6, b in 1:6]
        i = Instancia("dois_triangulos",c,[dep;fill(Demanda([1],[1]),5)],10,0)
        p = PoliticaClassica()
        r = resolver_mestre(i,p;optimizer)
        @test r.rastro[1].evento == :subciclos
        @test r.rastro[1].limite == 6
        @test r.rastro[1].subciclos == [[4,5,6]]
        @test r.cortes_conectividade >= 1
        @test r.melhor.total == enumerar_rotas(i,p).melhor.total == 24
        @test r.encerramento == :limite
        @test r.rastro[end].limite >= r.melhor.total
        @test r.avaliacoes == r.cortes_exclusao == 1
    end

    @testset "Piso negativo por arredondamento" begin
        c = custos_euclidianos([[1,1],[0,0],[2,2]])
        ds = [dep,Demanda([4],[1]),Demanda([4,8],[1//2,1//2])]
        i = Instancia("desvio_negativo",c,ds,10,2)
        p = Politica(1//10,2//5)
        r = resolver_mestre(i,p;optimizer)
        @test r.piso == -1
        @test r.limite_inferior == r.melhor.total
        @test r.rastro[1].limite == 4
        @test r.melhor.metricas.custo == -1
        @test r.melhor.total == enumerar_rotas(i,p;validar_cenarios=true).melhor.total == 4
        @test r.encerramento == :esgotado
        @test r.avaliacoes == r.cortes_exclusao == 1
    end

    @testset "Prazo com rota viavel e limite inferior" begin
        c = [a==b ? 0 : (a<=3)==(b<=3) ? 1 : 10 for a in 1:6, b in 1:6]
        i = Instancia("prazo",c,[dep;fill(Demanda([1],[1]),5)],10,0)
        p = PoliticaClassica()
        curto = resolver_mestre(i,p;optimizer,limite_segundos=0)
        longo = resolver_mestre(i,p;optimizer,limite_segundos=30)
        @test curto.encerramento == :tempo && curto.resolucoes == 0
        @test curto.melhor.rota == [1,2,3,4,5,6,1] && curto.avaliacoes == 1
        @test curto.limite_inferior == 6 < longo.melhor.total == 24
        @test longo.limite_inferior == longo.melhor.total <= curto.melhor.total
        @test longo.encerramento == :limite
        @test_throws ArgumentError resolver_mestre(i,p;optimizer,limite_segundos=-1)
    end

    @testset "Menor custo planejado perde no custo completo" begin
        c = [0 3 3 3; 3 0 4 2; 3 4 0 2; 3 2 2 0]
        ds = [dep,Demanda([4],[1]),Demanda([4,8],[1//2,1//2]),Demanda([1],[1])]
        i = Instancia("mudanca_de_incumbente",c,ds,12,8)
        p = PoliticaClassica()
        r = resolver_mestre(i,p;optimizer)
        @test r.rastro[1].limite == 10
        @test r.rastro[1].avaliado == 17
        @test r.melhor.planejado == 12
        @test r.melhor.metricas.custo == 2
        @test r.melhor.total == enumerar_rotas(i,p;validar_cenarios=true).melhor.total == 14
    end

    @testset "Rota unitaria e capacidade esperada" begin
        i = Instancia("unitaria",[0 3; 3 0],[dep,Demanda([1],[1])],5,0)
        r = resolver_mestre(i,PoliticaClassica();optimizer)
        @test r.melhor.rota == [1,2,1]
        @test r.melhor.total == 6
        @test r.encerramento == :rota_unitaria && r.resolucoes == 0
        j = Instancia("excesso",[0 1 1; 1 0 1; 1 1 0],
                      [dep,Demanda([3],[1]),Demanda([3],[1])],5,0)
        @test_throws ArgumentError resolver_mestre(j,PoliticaClassica();optimizer)
    end
end

function casos_comparadores()
    anteriores = casos_controle()
    base, empate = anteriores[2].instancia, anteriores[8].instancia
    rt, zero = anteriores[4].instancia, anteriores[5].instancia
    dep = Demanda([0], [1])
    igual55 = Instancia("igualdade_55", base.c,
        [dep,Demanda([3],[1]),Demanda([4,8],[9//20,11//20])],10,2)
    media_futura = Instancia("media_e_risco_dos_restantes",
        [0 3 4 10; 3 0 5 11; 4 5 0 10; 10 11 10 0],
        [dep,Demanda([4],[1]),Demanda([2],[1]),Demanda([1,7],[17//20,3//20])],10,2)
    m(c,bf=0,rt=0,pr=0) = Metricas(racional(c),racional(bf),racional(rt),racional(pr))
    r = [1,2,3,1]
    [
        (nome="Classica: BF sem PR",instancia=base,rota=r,politica=PoliticaClassica(),esperado=m(5,1//2)),
        (nome="Risco 55: prosseguir",instancia=base,rota=r,politica=PoliticaRisco(11//20),esperado=m(5,1//2)),
        (nome="Risco: igualdade em 50",instancia=base,rota=r,politica=PoliticaRisco(1//2),esperado=m(2,0,0,1)),
        (nome="Distancia: PR de desvio 2",instancia=base,rota=r,politica=PoliticaDistancia(),esperado=m(2,0,0,1)),
        (nome="Risco: igualdade em 55",instancia=igual55,rota=r,politica=PoliticaRisco(11//20),esperado=m(2,0,0,1)),
        (nome="Risco 65: BF de probabilidade 55",instancia=igual55,rota=r,politica=PoliticaRisco(13//20),esperado=m(11//2,11//20)),
        (nome="Distancia: empate prossegue",instancia=empate,rota=r,politica=PoliticaDistancia(),esperado=m(5,1//2)),
        (nome="Classica: RT antes do fim",instancia=rt,rota=[1,2,3,4,1],politica=PoliticaClassica(),esperado=m(3,0,1//2)),
        (nome="Risco: RT antes do fim",instancia=rt,rota=[1,2,3,4,1],politica=PoliticaRisco(11//20),esperado=m(3,0,1//2)),
        (nome="Distancia: PR antecipa RT",instancia=rt,rota=[1,2,3,4,1],politica=PoliticaDistancia(),esperado=m(1,0,0,1//2)),
        (nome="Distancia: media e soma de todos os restantes",instancia=media_futura,rota=[1,2,3,4,1],politica=PoliticaDistancia(),esperado=m(2,0,0,1)),
        (nome="Classica: falha futura em C",instancia=media_futura,rota=[1,2,3,4,1],politica=PoliticaClassica(),esperado=m(33//10,3//20)),
        (nome="Risco: falha futura em C",instancia=media_futura,rota=[1,2,3,4,1],politica=PoliticaRisco(11//20),esperado=m(33//10,3//20)),
        (nome="Classica: zero no ultimo",instancia=zero,rota=r,politica=PoliticaClassica(),esperado=m(0)),
        (nome="Risco: zero no ultimo",instancia=zero,rota=r,politica=PoliticaRisco(11//20),esperado=m(0)),
        (nome="Distancia: zero no ultimo",instancia=zero,rota=r,politica=PoliticaDistancia(),esperado=m(0)),
    ]
end

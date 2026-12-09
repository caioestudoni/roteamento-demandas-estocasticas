function casos_controle()
    deposito = Demanda([0], [1])
    c = [0 3 4; 3 0 5; 4 5 0]
    rota = [1,2,3,1]
    base = Instancia("BF_PR", c,
        [deposito, Demanda([4],[1]), Demanda([4,8],[1//2,1//2])], 10, 2)
    nada = Instancia("sem_recurso", c,
        [deposito, Demanda([1],[1]), Demanda([1],[1])], 10, 2)
    c4 = [0 3 4 5; 3 0 5 4; 4 5 0 3; 5 4 3 0]
    rt = Instancia("RT", c4,
        [deposito, Demanda([2,4],[1//2,1//2]), Demanda([6],[1]), Demanda([1],[1])], 10, 2)
    ultimo_zero = Instancia("zero_no_ultimo", c,
        [deposito, Demanda([2,4],[1//2,1//2]), Demanda([6],[1])], 10, 2)
    proximo = Instancia("distancia_prosseguir", [0 3 4; 3 0 1; 4 1 0], base.demandas, 10, 2)
    empate = Instancia("distancia_empate", [0 4 4; 4 0 3; 4 3 0], base.demandas, 10, 2)
    depois_bf = Instancia("seguir_apos_BF", c4,
        [deposito, Demanda([2,8],[9//10,1//10]), Demanda([1,4],[4//5,1//5]),
         Demanda([1,9],[1//2,1//2])], 10, 2)
    esperado(custo, bf=0, rt=0, pr=0) = Metricas(racional(custo),racional(bf),racional(rt),racional(pr))
    [
        (nome="Sem recurso", instancia=nada, rota=rota, politica=Politica(1//10,9//10), esperado=esperado(0)),
        (nome="BF controlado", instancia=base, rota=rota, politica=Politica(3//5,9//10), esperado=esperado(5,1//2)),
        (nome="PR por risco alto", instancia=base, rota=rota, politica=Politica(1//10,2//5), esperado=esperado(2,0,0,1)),
        (nome="RT antes do fim", instancia=rt, rota=[1,2,3,4,1], politica=Politica(1//10,9//10), esperado=esperado(3,0,1//2)),
        (nome="Zero no ultimo cliente", instancia=ultimo_zero, rota=rota, politica=Politica(1//10,9//10), esperado=esperado(0)),
        (nome="Intermediario: PR", instancia=base, rota=rota, politica=Politica(1//10,9//10), esperado=esperado(2,0,0,1)),
        (nome="Intermediario: prosseguir", instancia=proximo, rota=rota, politica=Politica(1//10,9//10), esperado=esperado(5,1//2)),
        (nome="Intermediario: empate", instancia=empate, rota=rota, politica=Politica(1//10,9//10), esperado=esperado(5,1//2)),
        (nome="Sem PR adicional apos BF", instancia=depois_bf, rota=[1,2,3,4,1], politica=Politica(1//4,3//10),
         esperado=esperado(31//5,3//100,0,49//50)),
    ]
end

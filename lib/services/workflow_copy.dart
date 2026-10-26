import 'language_service.dart';

/// Stable category/status IDs remain in storage; only display text is translated.
class WorkflowCopy {
  static const Map<String, Map<String, String>> labels = {
    "Job updated": {
      "fr": "Travail mis \u00e0 jour",
      "pt": "Trabalho atualizado",
      "sw": "Kazi imesasishwa"
    },
    "Jobs & schedules": {
      'fr': "Travaux et horaires",
      'pt': "Trabalhos e agendas",
      'sw': "Kazi na ratiba"
    },
    "Job details": {
      'fr': "Détails du travail",
      'pt': "Detalhes do trabalho",
      'sw': "Maelezo ya kazi"
    },
    "Working hours": {
      'fr': "Horaires de travail",
      'pt': "Horário de trabalho",
      'sw': "Saa za kazi"
    },
    "Accept": {'fr': "Accepter", 'pt': "Aceitar", 'sw': "Kubali"},
    "Decline": {'fr': "Refuser", 'pt': "Recusar", 'sw': "Kataa"},
    "Start work": {
      'fr': "Commencer",
      'pt': "Iniciar trabalho",
      'sw': "Anza kazi"
    },
    "Mark completed": {
      'fr': "Terminer",
      'pt': "Marcar como concluído",
      'sw': "Weka imekamilika"
    },
    "Propose / reschedule": {
      'fr': "Proposer / replanifier",
      'pt': "Propor / reagendar",
      'sw': "Pendekeza / badili ratiba"
    },
    "Cancel request": {
      'fr': "Annuler la demande",
      'pt': "Cancelar pedido",
      'sw': "Ghairi ombi"
    },
    "Create quotation": {
      'fr': "Créer un devis",
      'pt': "Criar orçamento",
      'sw': "Tengeneza nukuu"
    },
    "Compare quotations": {
      'fr': "Comparer les devis",
      'pt': "Comparar orçamentos",
      'sw': "Linganisha nukuu"
    },
    "Report an issue / dispute": {
      'fr': "Signaler un problème / litige",
      'pt': "Relatar problema / disputa",
      'sw': "Ripoti tatizo / mgogoro"
    },
    "Agree": {'fr': "Accepter", 'pt': "Concordar", 'sw': "Kubali"},
    "Back": {'fr': "Retour", 'pt': "Voltar", 'sw': "Rudi"},
    "Continue": {'fr': "Continuer", 'pt': "Continuar", 'sw': "Endelea"},
    "Close": {'fr': "Fermer", 'pt': "Fechar", 'sw': "Funga"},
    "Load more": {
      'fr': "Afficher plus",
      'pt': "Carregar mais",
      'sw': "Onyesha zaidi"
    },
    "Refresh": {'fr': "Actualiser", 'pt': "Atualizar", 'sw': "Onyesha upya"},
    "Service needed *": {
      'fr': "Service souhaité *",
      'pt': "Serviço necessário *",
      'sw': "Huduma inayohitajika *"
    },
    "Your full name *": {
      'fr': "Votre nom complet *",
      'pt': "Nome completo *",
      'sw': "Jina lako kamili *"
    },
    "Phone number *": {
      'fr': "Numéro de téléphone *",
      'pt': "Número de telefone *",
      'sw': "Namba ya simu *"
    },
    "City / town *": {
      'fr': "Ville / localité *",
      'pt': "Cidade / vila *",
      'sw': "Jiji / mji *"
    },
    "Service location / address *": {
      'fr': "Adresse du service *",
      'pt': "Local / endereço do serviço *",
      'sw': "Mahali / anwani ya huduma *"
    },
    "Additional details / description": {
      'fr': "Détails / description",
      'pt': "Detalhes / descrição",
      'sw': "Maelezo zaidi"
    },
    "Submit Request": {
      'fr': "Envoyer la demande",
      'pt': "Enviar pedido",
      'sw': "Tuma ombi"
    },
    "Request Service / Hire": {
      'fr': "Demander un service",
      'pt': "Solicitar serviço",
      'sw': "Omba huduma"
    },
    "Search services or providers": {
      'fr': "Rechercher des services",
      'pt': "Pesquisar serviços",
      'sw': "Tafuta huduma"
    },
    "Labor": {'fr': "Main-d’œuvre", 'pt': "Mão de obra", 'sw': "Kazi"},
    "Materials": {'fr': "Matériaux", 'pt': "Materiais", 'sw': "Vifaa"},
    "Service": {'fr': "Service", 'pt': "Serviço", 'sw': "Huduma"},
    "Cost type": {
      'fr': "Type de coût",
      'pt': "Tipo de custo",
      'sw': "Aina ya gharama"
    },
    "Estimated duration (minutes)": {
      'fr': "Durée estimée (minutes)",
      'pt': "Duração estimada (minutos)",
      'sw': "Muda unaokadiriwa (dakika)"
    },
    "Plumbing": {'fr': "Plomberie", 'pt': "Canalização", 'sw': "Ufundi bomba"},
    "Electrical": {'fr': "Électricité", 'pt': "Eletricidade", 'sw': "Umeme"},
    "Cleaning": {'fr': "Nettoyage", 'pt': "Limpeza", 'sw': "Usafi"},
    "Mechanic": {'fr': "Mécanique", 'pt': "Mecânica", 'sw': "Ufundi magari"},
    "Painting": {'fr': "Peinture", 'pt': "Pintura", 'sw': "Upakaji rangi"},
    "Gardening": {'fr': "Jardinage", 'pt': "Jardinagem", 'sw': "Bustani"},
    "Carpentry": {'fr': "Menuiserie", 'pt': "Carpintaria", 'sw': "Useremala"},
    "Moving": {
      'fr': "Déménagement",
      'pt': "Mudanças",
      'sw': "Kuhamisha mizigo"
    },
    "Beauty": {'fr': "Beauté", 'pt': "Beleza", 'sw': "Urembo"},
    "Construction": {'fr': "Construction", 'pt': "Construção", 'sw': "Ujenzi"},
    "IT & Technology": {
      'fr': "Informatique",
      'pt': "Informática e tecnologia",
      'sw': "TEHAMA"
    },
    "Other": {'fr': "Autres", 'pt': "Outros", 'sw': "Nyingine"},
    "requested": {'fr': "demandé", 'pt': "solicitado", 'sw': "imeombwa"},
    "pending": {'fr': "en attente", 'pt': "pendente", 'sw': "inasubiri"},
    "accepted": {'fr': "accepté", 'pt': "aceite", 'sw': "imekubaliwa"},
    "declined": {'fr': "refusé", 'pt': "recusado", 'sw': "imekataliwa"},
    "in_progress": {'fr': "en cours", 'pt': "em curso", 'sw': "inaendelea"},
    "completed": {'fr': "terminé", 'pt': "concluído", 'sw': "imekamilika"},
    "cancelled": {'fr': "annulé", 'pt': "cancelado", 'sw': "imeghairiwa"},
    "New service request": {
      'fr': "Nouvelle demande de service",
      'pt': "Novo pedido de serviço",
      'sw': "Ombi jipya la huduma"
    },
    "Quotation updated": {
      'fr': "Devis mis à jour",
      'pt': "Orçamento atualizado",
      'sw': "Nukuu imesasishwa"
    },
    "Open the service record to view its current status.": {
      'fr': "Ouvrez le dossier pour consulter son statut.",
      'pt': "Abra o pedido para ver o estado atual.",
      'sw': "Fungua rekodi ya huduma uone hali yake."
    },
  };
  static String text(String english, {String? language}) =>
      labels[english]?[language ?? LanguageService().currentCode] ?? english;
}

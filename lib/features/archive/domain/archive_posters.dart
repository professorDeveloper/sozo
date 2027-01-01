/// Original posters of films the Archive lends, free to use: the source and the
/// licence of each are in assets/posters/CREDITS.md. The Archive itself offers
/// a frame of the film, 180 pixels wide and often of its title card.
abstract final class ArchivePosters {
  static const Map<String, String> _films = {
    'AStarIsBorn': 'a_star_is_born',
    'BattleshipPotemkin': 'battleship_potemkin',
    'BigBuckBunny_124': 'big_buck_bunny',
    'CarnivalofSouls': 'carnival_of_souls',
    'CarnivalOfSouls_ipod': 'carnival_of_souls',
    'CosmosLaundromatFirstCycle': 'cosmos_laundromat',
    'Cyrano_DeBergerac': 'cyrano_de_bergerac',
    'doa_1949': 'd_o_a',
    'Detour': 'detour',
    'Detour_66': 'detour',
    'detour_ipod': 'detour',
    'ElephantsDream': 'elephants_dream',
    'gullivers_travels1939': 'gulliver_s_travels',
    'GulliversTravels720p_652': 'gulliver_s_travels',
    'his_girl_friday': 'his_girl_friday',
    'his_girl_friday_ipod': 'his_girl_friday',
    'HisGirlFriday': 'his_girl_friday',
    'house_on_haunted_hill_ipod': 'house_on_haunted_hill',
    'The_House_On_Haunted_Hill': 'house_on_haunted_hill',
    'Intolerance': 'intolerance',
    'meet_john_doe': 'meet_john_doe',
    'meet_john_doe_ipod': 'meet_john_doe',
    'mr_robinson_crusoe': 'mr_robinson_crusoe',
    'NothingSacred': 'nothing_sacred',
    'Popeye_meetsSinbadtheSailor': 'popeye_the_sailor_meets_sindbad_the_sailor',
    'RidersofDestiny_': 'riders_of_destiny',
    'ScarletStreet': 'scarlet_street',
    'scarlet_street_ipod': 'scarlet_street',
    'Sintel': 'sintel',
    'Sita_Sings_the_Blues': 'sita_sings_the_blues',
    'steamboat_bill_ipod': 'steamboat_bill_jr',
    'SteamboatBillJr': 'steamboat_bill_jr',
    'Tears-of-Steel': 'tears_of_steel',
    'DasKabinettdesDoktorCaligariTheCabinetofDrCaligari':
        'the_cabinet_of_dr_caligari',
    'CC_1916_09_04_TheCount': 'the_count',
    'CC_1916_05_15_TheFloorwalker': 'the_floorwalker',
    'The_General_Buster_Keaton': 'the_general',
    'TheGeneral': 'the_general',
    'the_general_ipod': 'the_general',
    'TheGoat': 'the_goat',
    'Hitch_Hiker': 'the_hitch_hiker',
    'CC_1917_06_17_TheImmigrant': 'the_immigrant',
    'iron_mask': 'the_iron_mask',
    'lost_world': 'the_lost_world',
    'lost_world_ACM': 'the_lost_world',
    'TheLuckyTexan': 'the_lucky_texan',
    'TheMostDangerousGame': 'the_most_dangerous_game',
    'CC_1916_10_02_ThePawnshop': 'the_pawnshop',
    'ThePhantomoftheOpera': 'the_phantom_of_the_opera',
    'ThePhantomOfTheOpera_364': 'the_phantom_of_the_opera',
    'CC_1916_12_04_TheRink': 'the_rink',
    'TheStranger_0': 'the_stranger',
    'TheStranger720p': 'the_stranger',
    'the_stranger_film': 'the_stranger',
    'WhiteZombie': 'white_zombie',
    'white_zombie': 'white_zombie',
  };

  static Iterable<String> get identifiers => _films.keys;

  static bool has(String? identifier) => _films.containsKey(identifier);

  static String? assetFor(String identifier) {
    final name = _films[identifier];
    return name == null ? null : 'assets/posters/$name.webp';
  }
}

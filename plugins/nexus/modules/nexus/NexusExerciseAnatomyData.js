.pragma library

// Exact anatomical geometry ported from `90_System/95_Media_Assets/Exercise/Anatomy/muscle-map.svg`
// (viewBox: 0 0 72 98) and equipment/muscle icons from `90_System/93_Configuration/Custom_Views/Exercise/Exercise.css`
// and `.obsidian/snippets/02_Components.css`.

const RAW_BODY_PATHS = [
    "m 11.671635,6.3585449 -0.0482,-2.59085 4.20648,-2.46806 4.42769,2.95361 -0.0405,1.94408 0.24197,-3.34467 -2.03129,-2.31103004 -2.84508,-0.51629 -2.20423,0.52915 -1.9363,2.63077004 z",
    "m 19.748825,6.7034949 0.0203,-2.20747 -3.96689,-2.7637 -3.74099,2.23559 -0.006,2.63528 -0.60741,0.0403 0.27408,1.82447 0.97635,0.33932 0.44244,2.1802901 1.82222,2.06556 2.03518,-0.0607 1.79223,-1.94408 0.35957,-2.2406601 0.97616,-0.33932 0.25159,-1.78416 z",
    "m 17.255895,87.868445 0.1243,3.45228 0.28983,1.20638 h 0.87136 l 0.24897,-0.83181 0.29058,-0.0416 -0.0624,0.83181 1.09914,-0.33332 0.29058,-0.16629 1.24444,-0.27033 0.0416,-0.97748 -1.20319,-2.03743 -0.82974,-1.0399 -2.03294,-0.83181 z",
    "m 21.404635,64.784375 0.1243,1.12295 -0.87118,1.08171 -0.29058,1.70599 -0.58116,0.24933 -0.49774,-2.57866 -0.33182,-0.91486 0.29058,-0.58247 z m -3.85853,0.0832 0.6224,1.74685 1.3273,2.57867 -0.33182,2.37095 -0.95423,-2.66209 -0.78738,-1.49734 z m 4.97811,-2.37039 -0.95423,5.11609 0.62241,-0.33295 0.49773,1.66381 z",
    "m 14.433335,87.868265 -0.12448,3.45228 -0.29058,1.20637 h -0.87118 l -0.24877,-0.83181 -0.29059,-0.0416 0.0623,0.83181 -1.09934,-0.33333 -0.29058,-0.16629 -1.2448,-0.27033 -0.0412,-0.97747 1.2031899,-2.03781 0.82975,-1.04009 2.03294,-0.83181 z",
    "m 10.284405,64.784375 -0.12448,1.12295 0.87118,1.08171 0.29058,1.70599 0.58116,0.24933 0.49774,-2.57866 0.33182,-0.91486 -0.29058,-0.58247 z m 3.85854,0.0832 -0.62241,1.74685 -1.32767,2.57867 0.33182,2.37095 0.95423,-2.66209 0.78832,-1.4964 z m -4.9786799,-2.37058 0.9542299,5.11609 -0.6223999,-0.33313 -0.49793,1.6638 z",
    "m 3.2054751,27.370125 0.005,3.09419 -0.57959,1.91184 -0.54539,-2.41185 z",
    "m 4.3904451,43.563145 -1.5198,0.0506 -0.76631,-0.67112 -1.21261996,2.15767 -0.86245,3.32873 0.49386,0.22113 0.59814996,-2.20238 0.50016,0.25356 -0.35639,2.49422 0.62382,0.24345 0.41402,-2.49194 0.55839,0.17851 -0.2262,2.76603 0.76938,0.32268 0.25788,-2.86764 0.4578,-0.0181 0.16611,2.65239 0.65997,0.2633 0.0712,-4.56643 0.34158,-0.19428 1.35316,1.68367 0.32832,-0.34354 -0.72644,-2.0551 z",
    "m 28.325215,27.370125 -0.005,3.09419 0.57959,1.91184 0.54538,-2.41185 z",
    "m 27.140245,43.563145 1.5198,0.0506 0.76631,-0.67111 1.21262,2.15766 0.86245,3.32873 -0.49386,0.22113 -0.59815,-2.20238 -0.50016,0.25356 0.35639,2.49422 -0.62382,0.24345 -0.41402,-2.49194 -0.55839,0.17851 0.2262,2.76603 -0.76938,0.32268 -0.25788,-2.86764 -0.4578,-0.0181 -0.16611,2.6524 -0.65997,0.26329 -0.0712,-4.56643 -0.34158,-0.19428 -1.35316,1.68368 -0.32832,-0.34355 0.72644,-2.0551 z",
    "m 48.157455,6.3585449 0.44208,-0.14964 0.16111,0.16427 1.48163,4.0475101 2.32401,1.45118 2.39971,-1.52387 0.97577,-3.6896901 0.52752,-0.55908 0.23367,0.0981 0.24198,-3.34467 -2.03129,-2.31103004 -2.84509,-0.51629 -2.20422,0.52915 -1.93631,2.63077004 z",
    "M 40.716955,42.424835 l -1.5182,0.0863 -0.78184,-0.65295 -1.16168,2.1855 -0.78414,3.34805 0.49892,0.20949 0.54632,-2.2158 0.50597,0.24175 -0.29779,2.5019 0.62936,0.22875 0.35546,-2.50096 0.56242,0.16536 -0.16126,2.77057 0.77674,0.30455 0.19056,-2.87291 0.45724,-0.0289 0.22827,2.64778 0.66597,0.24774 -0.0359,-4.56685 0.33693,-0.20224 1.39227,1.65147 0.32017,-0.35115 -0.77444,-2.03749 z",
    "M 64.301385,42.592325 l 1.51839,0.0828 0.78033,-0.65476 1.16673,2.18281 0.79187,3.34623 -0.49843,0.21064 -0.55144,-2.21453 -0.50541,0.24292 0.30356,2.5012 -0.62882,0.23021 -0.36124,-2.50014 -0.56203,0.16666 0.16765,2.77019 -0.77603,0.30634 -0.19719,-2.87245 -0.45732,-0.0278 -0.22215,2.64829 -0.66539,0.24928 0.0254,-4.56692 -0.3374,-0.20146 -1.38845,1.65469 -0.32098,-0.35041 0.76973,-2.03928 z",
    "m 51.176145,64.073985 -1.20605,3.01461 0.70738,0.26558 0.89754,3.51771 -0.55801,-4.01191 z m -5.08496,-3.15003 0.63355,1.8609 0.16813,2.03261 0.61314,1.93117 -0.90585,-0.0851 -0.28534,2.15982 z",
    "m 54.019305,64.073985 1.20605,3.01461 -0.70737,0.26558 -0.89755,3.51771 0.55802,-4.01191 z m 5.08496,-3.15003 -0.63355,1.8609 -0.16813,2.03261 -0.61313,1.93117 0.90584,-0.0851 0.28534,2.15982 z",
    "M 50.933115,88.340995 l 0.85194,1.3581 0.37189,0.79238 -0.15588,1.21774 -0.76984,0.74446 -1.51185,0.12543 -1.1299,-0.29192 -0.24225,-0.95894 0.80765,-1.30405 -0.22562,-0.85987 0.29679,-0.84153 -0.0194,-1.81524 1.53568,-0.54817 z m -1.19598,0.4675 0.15943,1.25776 -0.6023,0.97431 m -0.54436,0.29544 1.06474,0.40084 1.55326,-0.65137 z",
    "M 54.262335,88.340995 l -0.85194,1.3581 -0.37189,0.79238 0.15589,1.21774 0.76983,0.74446 1.51186,0.12543 1.12989,-0.29192 0.24225,-0.95894 -0.80765,-1.30405 0.22563,-0.85987 -0.29679,-0.84153 0.0194,-1.81524 -1.53568,-0.54817 z m 1.19598,0.4675 -0.15943,1.25776 0.6023,0.97431 m 0.54436,0.29544 -1.06474,0.40084 -1.55326,-0.65137 z"
];

const RAW_MUSCLE_GROUPS = {
    "neck": [
        "m 13.304665,11.910505 1.64975,2.35202 0.74426,2.62159 -1.73486,-1.38354 -0.86649,-2.97104 z",
        "m 18.385135,11.910505 -1.64975,2.35202 -0.74538,2.62234 1.73486,-1.38354 0.86649,-2.97104 z",
        "m 52.369695,12.105075 -2.35767,-1.55045 -1.47119,-3.9514301 -0.60741,0.0403 0.27409,1.82447 0.97635,0.33932 0.7613,2.2157201 0.33017,1.06849 0.0895,2.14894 1.16448,0.008 0.10563,-0.70833 0.54716,-0.0606 z m 1.01793,1.47595 0.23768,0.64982 1.38107,-0.004 0.01,-2.38784 0.25971,-0.79061 0.57215,-2.1698001 0.76359,-0.41018 0.25158,-1.78416 -0.62859,0.0193 -1.08488,3.8998101 -2.39725,1.46684 0.2768,1.48507 z"
    ],
    "shoulders": [
        "m 19.047795,13.248365 3.55748,1.97916 0.72653,-0.35074 z m -0.107,0.43288 -0.37119,1.73073 2.1846,0.53561 1.40116,-0.49436 z",
        "m 22.922305,15.657195 0.75814,-0.41 2.40806,1.66799 1.17364,1.50707 0.62662,1.5626 -0.0464,3.70194 -1.3284,-1.72153 0.0407,-2.59376 -0.48842,-0.50049 c 0,0 -3.09778,-3.19058 -3.14371,-3.21401 z m -0.2409,0.10873 c -0.001,0.0525 3.32987,3.54733 3.32987,3.54733 l 0.10067,3.10396 -1.15426,-1.97782 -2.22547,-0.94804 -1.56576,-2.88481 z",
        "m 12.624785,13.248365 -3.5574599,1.97916 -0.72653,-0.35074 z m 0.107,0.43288 0.37119,1.73073 -2.18459,0.53561 -1.4011499,-0.49436 z",
        "m 8.7502951,15.657195 -0.75814,-0.41 -2.40806,1.66799 -1.17364,1.50707 -0.62662,1.56259 0.0464,3.70195 1.3284,-1.72153 -0.0407,-2.59376 0.48843,-0.5005 c 0,0 3.09777,-3.19057 3.1437,-3.214 z m 0.2409,0.10873 c 0.002,0.0525 -3.32987,3.54733 -3.32987,3.54733 l -0.10067,3.10396 1.15426,-1.97782 2.22547,-0.94804 1.5657499,-2.88481 z",
        "M 42.201,16.586 L 40.626,18.152 L 39.736,20.156 L 43.992,15.155 Z",
        "M 62.863,16.686 L 64.438,18.251 L 65.328,20.255 L 61.073,15.254 Z"
    ],
    "biceps": [
        "m 27.621665,30.814715 -0.33838,1.70499 -1.81932,-2.54418 -0.6629,-1.26895 z m -2.85271,-2.6096 c -0.0259,-0.0144 -0.0536,-0.0254 -0.0824,-0.0324 l -1.48333,-4.95503 1.00456,-2.08428 1.65511,1.74532 2.23034,6.67667 0.0415,0.93739 c -1.06528,-0.84215 -2.18962,-1.60679 -3.36434,-2.28803 z m 1.6945,-5.75654 1.64893,6.43421 -0.36469,-4.92266 z",
        "m 4.0746451,30.814715 0.33838,1.70499 1.81931,-2.54418 0.66289,-1.26895 z m 2.8527,-2.6096 c 0.0259,-0.0144 0.0536,-0.0254 0.0824,-0.0324 l 1.48332,-4.95503 -1.00455,-2.08428 -1.65509,1.74532 -2.23034,6.67667 -0.0415,0.93739 c 1.06528,-0.84215 2.18961,-1.60679 3.36433,-2.28803 z m -1.6945,-5.75654 -1.64891,6.43421 0.36468,-4.92266 z"
    ],
    "forearms": [
        "m 26.955425,32.969125 1.30083,10.28927 -1.10778,0.01 -1.89387,-7.99609 0.19174,-4.53719 z m 1.21978,-1.94971 -0.58729,2.58635 1.11876,9.15614 0.55849,-0.21663 0.2304,-6.77018 z",
        "m 4.5752651,32.969125 -1.30083,10.28927 1.10778,0.01 1.89387,-7.99609 -0.19174,-4.53719 z m -1.21978,-1.94971 0.58728,2.58635 -1.11875,9.15614 -0.55849,-0.21663 -0.2304,-6.77018 z",
        "M 40.775,29.006 L 42.870,27.644 L 42.187,29.635 L 42.603,34.383 L 40.799,42.081 L 39.814,42.253 Z",
        "M 39.665,42.242 L 38.305,41.501 L 37.998,34.491 L 38.635,31.429 L 39.245,30.209 L 40.625,28.994 Z",
        "M 65.204,42.420 L 63.925,29.007 L 61.764,27.798 L 62.786,29.733 L 62.397,34.555 L 64.219,42.248 Z",
        "M 64.075,28.993 L 65.353,42.405 L 66.712,41.663 L 67.002,34.653 L 66.358,31.591 L 65.745,30.373 Z"
    ],
    "chest": [
        "m 20.337455,17.085495 1.72942,3.09103 1.890,0.94 -0.5,0.3 -6.8, -2.1 z",
        "m 16.66,19.72 6.8,2.1 -0.65,0.5 -0.90604,2.63773 -2.09968,0.86537 -3.34524,-1.655 0.2,-3.8 z",
        "m 11.351215,17.085495 -1.7294199,3.09103 -1.890,0.94 0.5,0.3 6.8,-2.1 z",
        "m 15.03,19.72 -6.8,2.1 0.65,0.5 0.90586,2.63773 2.0996699,0.86537 3.34636,-1.655 -0.2,-3.8 z"
    ],
    "abdominals": [
        "m 19.641935,34.707615 1.81341,-1.36479 0.15748,1.83347 1.28642,2.37338 -1.98044,2.73652 -1.03109,0.16554 -0.37026,-3.88816 z",
        "M 19.289,26.152 l -3.11202 -1.40604 0.0937 2.27965 2.80119 1.43603 z M 21.224,27.820 l -1.29355 0.7212 0.14997 -1.70898 z M 20.171,26.183 l 2.47968 -1.03241 -0.9336 2.52093 z M 21.702,27.921 l -1.69005 1.03372 -0.28871 2.0678 1.64975 -1.07533 z",
        "M 18.791,29.025 l -0.0622 1.62387 -2.30308 -0.49961 -0.12448 -2.21722 z M 18.635,31.429 l 0.0311 1.99844 -2.20953 0.59391 -0.0311 -3.1227 z M 21.290,30.444 l -1.48383 1.03372 -0.20622 2.10905 1.64862 -1.32355 z",
        "m 12.045985,34.707615 -1.81341,-1.36479 -0.15748,1.83347 -1.2856799,2.37432 1.9804499,2.73595 1.03109,0.16554 0.37119,-3.88721 z",
        "m 15.636055,44.919735 -0.60647,-5.91209 -0.015,-3.84879 -2.18479,-1.07533 -0.24746,7.03017 z",
        "m 16.051865,44.919165 0.60628,-5.91209 0.0154,-3.84915 2.18404,-1.07515 0.24746,7.03017 z",
        "m 12.399365,26.152365 3.11202,-1.40603 -0.0937,2.27965 -2.80138,1.4364 z m -1.93508,1.6685 1.29355,0.72139 -0.14997,-1.70899 z m 1.05303,-1.637 -2.4793099,-1.03259 0.93361,2.52148 z m -1.5316399,1.73729 1.6900499,1.03372 0.28871,2.06743 -1.64881,-1.07515 z",
        "M 12.897,29.025 l 0.0623 1.62387 2.30327 -0.49961 0.12448 -2.21703 z M 13.053,31.430 l -0.0309 1.99844 2.20973 0.59353 0.0311 -3.1227 z M 10.398,30.445 l 1.48384 1.0339 0.20622 2.10905 -1.64975 -1.32355 z"
    ],
    "adductors": [
        "m 14.404465,45.040075 0.0221,-0.0277 -0.14866,-0.37945 -3.10172,-3.40449 -0.23283,-0.0825 2.05918,5.32009 z m -1.17263,2.01833 1.27705,3.29948 0.42631,-4.04862 -0.25196,-0.64303 z",
        "m 17.284025,45.040455 -0.0221,-0.0281 0.14867,-0.37926 3.10171,-3.40449 0.23246,-0.0825 -2.05843,5.3199 z m 1.17263,2.01795 -1.27706,3.29948 -0.42631,-4.04843 0.25197,-0.64303 z",
        "m 22.063225,39.369605 v 4.21363 l -2.94574,5.82511 -1.86027,5.78349 0.19365,-4.0072 z m -3.24944,13.42596 -0.0649,0.15467 -1.21294,2.90207 0.78325,7.18803 1.23619,-0.66122 -1.0714,-6.69272 z",
        "m 9.6258251,39.369415 v 4.21363 l 2.9451699,5.8253 1.86028,5.78349 -0.19366,-4.0072 z m 3.2488699,13.42559 0.0647,0.15485 1.21294,2.90207 -0.78307,7.18803 -1.23618,-0.66102 1.0714,-6.69273 z"
    ],
    "abductors": [
        "M 50.191,41.481 L 44.740,39.690 L 43.830,41.580 L 43.431,44.301 Z",
        "M 55.274,41.079 L 61.354,45.519 L 60.640,42.150 L 59.740,39.860 Z"
    ],
    "quadriceps": [
        "m 23.419015,50.399125 -0.15504,4.75091 -2.40263,6.60949 0.7362,1.90021 2.36401,-8.34435 z m -0.58154,-11.60825 -0.15485,4.00722 1.31793,7.93154 0.61977,-6.40308 z m -0.38731,5.12268 -2.75152,6.07258 -0.62015,4.87425 1.16232,6.85771 2.51886,-6.98144 0.15504,-7.18764 z",
        "m 8.2694651,50.399125 0.15504,4.75053 2.4026299,6.60968 -0.73638,1.90021 -2.3640099,-8.34435 z m 0.58117,-11.60768 0.15503,4.00684 -1.31754,7.93154 -0.61978,-6.40308 z m 0.38769,5.1223 2.7515099,6.07239 0.61997,4.87425 -1.16232,6.85771 -2.5190499,-6.98163 -0.15504,-7.18801 z"
    ],
    "calves": [
        "m 18.251375,70.441125 0.29058,0.91486 0.6224,3.8681 0.0829,5.15733 -0.87136,5.03304 0.0412,-6.44714 -0.91242,-2.57848 -0.12561,-2.82837 z m 1.9915,2.32915 -0.20753,7.73637 -1.65949,6.23904 1.80478,-0.853 3.00816,-10.83583 -1.03727,-6.82095 z",
        "m 13.437675,70.440945 -0.29058,0.91486 -0.62241,3.86828 -0.0829,5.15733 0.87174,5.03304 -0.0418,-6.44714 0.91298,-2.57848 0.1243,-2.82837 z m -1.99151,2.32914 0.20735,7.73637 1.65968,6.23904 -1.80497,-0.85299 -3.0079799,-10.83584 1.03728,-6.82095 z",
        "M 50.568,67.512 L 51.669,72.509 L 51.379,75.532 L 51.292,76.825 L 48.983,76.825 Z",
        "M 50.218,67.512 L 48.633,76.825 L 46.283,76.825 L 45.533,74.263 L 46.783,67.088 Z",
        "M 46.386,77.175 L 51.269,77.175 L 50.701,85.598 L 49.037,86.233 Z",
        "M 54.628,67.512 L 53.526,72.509 L 53.816,75.532 L 53.903,76.825 L 56.213,76.825 Z",
        "M 54.978,67.512 L 56.563,76.825 L 58.912,76.825 L 59.662,74.263 L 58.412,67.088 Z",
        "M 53.927,77.175 L 58.810,77.175 L 56.158,86.233 L 54.495,85.598 Z"
    ],
    "traps": [
        "M 49.625,14.629 L 49.688,12.005 L 48.974,13.157 L 44.594,14.654 L 45.945,16.925 L 51.222,16.925 L 51.183,14.550 Z",
        "M 55.439,14.729 L 55.376,12.104 L 56.090,13.256 L 60.470,14.754 L 59.179,16.925 L 53.844,16.925 L 53.881,14.649 Z"
    ],
    "middle back": [
        "M 46.034,17.075 L 48.920,21.925 L 51.303,21.925 L 51.224,17.075 Z",
        "M 49.009,22.075 L 49.572,23.022 L 51.403,28.104 L 51.305,22.075 Z",
        "M 59.089,17.075 L 56.204,21.925 L 53.763,21.925 L 53.842,17.075 Z",
        "M 56.114,22.075 L 55.492,23.121 L 53.661,28.203 L 53.761,22.075 Z"
    ],
    "lats": [
        "M 44.144,15.285 L 39.888,20.286 L 39.426,22.749 L 41.263,21.510 L 44.025,20.355 L 45.663,23.400 L 49.103,23.400 Z",
        "M 45.771,23.600 L 45.872,23.789 L 47.009,29.286 L 47.023,30.400 L 51.080,30.400 L 51.053,28.314 L 49.185,23.600 Z",
        "M 47.026,30.600 L 47.086,35.145 L 51.156,36.255 L 51.082,30.600 Z",
        "M 60.921,15.384 L 65.176,20.385 L 65.290,22.849 L 63.801,21.609 L 61.039,20.454 L 59.455,23.400 L 56.022,23.400 Z",
        "M 59.347,23.600 L 59.192,23.888 L 58.055,29.385 L 58.042,30.400 L 53.986,30.400 L 54.012,28.413 L 55.918,23.600 Z",
        "M 58.039,30.600 L 57.979,35.245 L 53.908,36.354 L 53.983,30.600 Z"
    ],
    "triceps": [
        "M 43.593,21.039 L 44.920,23.967 L 43.615,25.653 L 43.186,27.069 L 39.209,29.802 Z",
        "M 43.459,20.972 L 39.075,29.735 L 38.871,25.461 L 39.407,23.674 L 41.242,21.927 Z",
        "M 61.376,21.213 L 60.056,24.145 L 61.330,26.199 L 61.657,27.251 L 65.780,29.966 Z",
        "M 61.510,21.146 L 65.914,29.899 L 66.108,25.624 L 65.568,23.839 L 63.729,22.096 Z"
    ],
    "lower back": [
        "m 51.733705,14.788555 0.53876,25.33066 0.48967,-0.0297 0.65658,-25.3387 -0.28147,-0.84188 -1.25059,-4.9e-4 z",
        "M 52.100,37.310 L 49.537,36.465 L 50.244,40.788 L 52.200,42.030 L 52.200,40.270 L 52.150,40.280 Z",
        "M 49.389,36.490 L 46.240,35.460 L 44.720,39.420 L 50.096,40.812 Z",
        "M 52.800,42.030 L 52.800,40.270 L 52.850,40.260 L 52.900,37.290 L 55.289,36.625 L 54.805,40.801 Z",
        "M 55.439,36.643 L 55.980,36.470 L 58.320,35.720 L 59.660,39.450 L 54.955,40.819 Z"
    ],
    "glutes": [
        "M 50.249,41.619 L 43.489,44.439 L 44.410,50.520 L 47.180,51.030 L 51.620,49.090 L 52.200,49.480 L 52.200,42.880 Z",
        "M 55.186,41.201 L 52.800,42.880 L 52.800,49.480 L 53.570,49.090 L 57.680,50.760 L 60.500,50.600 L 61.266,45.641 Z"
    ],
    "hamstrings": [
        "M 49.550,50.504 L 51.751,49.461 L 52.389,49.692 L 52.424,51.499 L 52.499,56.145 L 50.521,62.188 L 50.997,63.602 L 49.569,66.897 L 48.755,66.754 Z",
        "M 49.400,50.496 L 48.605,66.746 L 47.803,66.596 L 47.302,64.480 L 47.133,62.723 L 44.712,54.565 L 44.369,50.918 L 47.200,51.500 Z",
        "M 57.425,51.196 L 56.565,66.806 L 55.759,66.965 L 54.331,63.670 L 54.807,62.256 L 52.829,56.213 L 52.904,51.567 L 52.956,49.769 L 53.520,49.498 Z",
        "M 57.575,51.204 L 60.625,50.950 L 60.616,54.633 L 58.195,62.791 L 58.026,64.547 L 57.525,66.663 L 56.715,66.814 Z"
    ]
};

// Command opcodes for compiled absolute SVG paths:
// 0: moveTo(x, y)
// 1: lineTo(x, y)
// 2: bezierCurveTo(x1, y1, x2, y2, x, y)
// 3: closePath()
function compileSvgPath(d) {
    const tokens = String(d || "").match(/[a-zA-Z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?/gi);
    if (!tokens) return [];
    const ops = [];
    let i = 0;
    let cmd = "";
    let cx = 0.0, cy = 0.0;
    let sx = 0.0, sy = 0.0;

    while (i < tokens.length) {
        const tok = tokens[i];
        if (/^[a-zA-Z]$/.test(tok)) {
            cmd = tok;
            i++;
            if (cmd === "z" || cmd === "Z") {
                ops.push([3]);
                cx = sx;
                cy = sy;
                continue;
            }
        }
        if (i >= tokens.length) break;

        if (cmd === "M" || cmd === "m") {
            const dx = parseFloat(tokens[i++]);
            const dy = parseFloat(tokens[i++]);
            cx = (cmd === "m") ? (cx + dx) : dx;
            cy = (cmd === "m") ? (cy + dy) : dy;
            sx = cx;
            sy = cy;
            ops.push([0, cx, cy]);
            cmd = (cmd === "m") ? "l" : "L";
        } else if (cmd === "L" || cmd === "l") {
            const dx = parseFloat(tokens[i++]);
            const dy = parseFloat(tokens[i++]);
            cx = (cmd === "l") ? (cx + dx) : dx;
            cy = (cmd === "l") ? (cy + dy) : dy;
            ops.push([1, cx, cy]);
        } else if (cmd === "H" || cmd === "h") {
            const dx = parseFloat(tokens[i++]);
            cx = (cmd === "h") ? (cx + dx) : dx;
            ops.push([1, cx, cy]);
        } else if (cmd === "V" || cmd === "v") {
            const dy = parseFloat(tokens[i++]);
            cy = (cmd === "v") ? (cy + dy) : dy;
            ops.push([1, cx, cy]);
        } else if (cmd === "C" || cmd === "c") {
            const x1 = parseFloat(tokens[i++]);
            const y1 = parseFloat(tokens[i++]);
            const x2 = parseFloat(tokens[i++]);
            const y2 = parseFloat(tokens[i++]);
            const x = parseFloat(tokens[i++]);
            const y = parseFloat(tokens[i++]);
            if (cmd === "c") {
                ops.push([2, cx + x1, cy + y1, cx + x2, cy + y2, cx + x, cy + y]);
                cx += x;
                cy += y;
            } else {
                ops.push([2, x1, y1, x2, y2, x, y]);
                cx = x;
                cy = y;
            }
        } else {
            i++;
        }
    }
    return ops;
}

const COMPILED_BODY_PATHS = RAW_BODY_PATHS.map(compileSvgPath);
const COMPILED_MUSCLE_GROUPS = {};
const MUSCLE_KEYS = Object.keys(RAW_MUSCLE_GROUPS);
for (let k = 0; k < MUSCLE_KEYS.length; ++k) {
    const mName = MUSCLE_KEYS[k];
    COMPILED_MUSCLE_GROUPS[mName] = RAW_MUSCLE_GROUPS[mName].map(compileSvgPath);
}

function traceCompiledPaths(ctx, compiledList, ox, oy, scale) {
    ctx.beginPath();
    for (let p = 0; p < compiledList.length; ++p) {
        const ops = compiledList[p];
        for (let j = 0; j < ops.length; ++j) {
            const op = ops[j];
            const code = op[0];
            if (code === 0) {
                ctx.moveTo(ox + op[1] * scale, oy + op[2] * scale);
            } else if (code === 1) {
                ctx.lineTo(ox + op[1] * scale, oy + op[2] * scale);
            } else if (code === 2) {
                ctx.bezierCurveTo(
                    ox + op[1] * scale, oy + op[2] * scale,
                    ox + op[3] * scale, oy + op[4] * scale,
                    ox + op[5] * scale, oy + op[6] * scale
                );
            } else if (code === 3) {
                ctx.closePath();
            }
        }
    }
}

var MUSCLE_NAME_ALIASES = {
    "abs": "abdominals",
    "abdominals": "abdominals",
    "abdominal": "abdominals",
    "rectus abdominis": "abdominals",
    "core": "abdominals",
    "waist": "abdominals",
    "obliques": "obliques",
    "oblique": "obliques",
    "external obliques": "obliques",
    "serratus": "obliques",
    "abductors": "abductors",
    "abductor": "abductors",
    "hip abductors": "abductors",
    "hip abductor": "abductors",
    "gluteus medius": "abductors",
    "outer thigh": "abductors",
    "adductors": "adductors",
    "adductor": "adductors",
    "hip adductors": "adductors",
    "hip adductor": "adductors",
    "inner thigh": "adductors",
    "groin": "adductors",
    "biceps": "biceps",
    "bicep": "biceps",
    "biceps brachii": "biceps",
    "arms": "biceps",
    "triceps": "triceps",
    "tricep": "triceps",
    "triceps brachii": "triceps",
    "forearms": "forearms",
    "forearm": "forearms",
    "brachioradialis": "forearms",
    "wrist": "forearms",
    "wrists": "forearms",
    "chest": "chest",
    "pecs": "chest",
    "pec": "chest",
    "pectorals": "chest",
    "pectoralis": "chest",
    "pectoralis major": "chest",
    "shoulders": "shoulders",
    "shoulder": "shoulders",
    "delts": "shoulders",
    "delt": "shoulders",
    "deltoids": "shoulders",
    "deltoid": "shoulders",
    "anterior deltoid": "shoulders",
    "lateral deltoid": "shoulders",
    "rear deltoid": "shoulders",
    "posterior deltoid": "shoulders",
    "rotator cuff": "shoulders",
    "traps": "traps",
    "trap": "traps",
    "trapezius": "traps",
    "upper traps": "traps",
    "neck": "neck",
    "cervical": "neck",
    "sternocleidomastoid": "neck",
    "lats": "lats",
    "lat": "lats",
    "latissimus": "lats",
    "latissimus dorsi": "lats",
    "back": "lats",
    "middle back": "middle back",
    "mid back": "middle back",
    "upper back": "middle back",
    "rhomboids": "middle back",
    "rhomboid": "middle back",
    "teres major": "middle back",
    "lower back": "lower back",
    "low back": "lower back",
    "erector spinae": "lower back",
    "erectors": "lower back",
    "lumbar": "lower back",
    "glutes": "glutes",
    "glute": "glutes",
    "gluteus": "glutes",
    "gluteus maximus": "glutes",
    "hip": "glutes",
    "hips": "glutes",
    "quadriceps": "quadriceps",
    "quads": "quadriceps",
    "quad": "quadriceps",
    "legs": "quadriceps",
    "thigh": "quadriceps",
    "thighs": "quadriceps",
    "rectus femoris": "quadriceps",
    "vastus lateralis": "quadriceps",
    "hamstrings": "hamstrings",
    "hamstring": "hamstrings",
    "biceps femoris": "hamstrings",
    "posterior thigh": "hamstrings",
    "calves": "calves",
    "calf": "calves",
    "gastrocnemius": "calves",
    "soleus": "calves",
    "shins": "calves",
    "tibialis": "calves",
    "cardio": "quadriceps",
    "mobility": "shoulders"
};

const _SORTED_MUSCLE_ALIAS_KEYS = Object.keys(MUSCLE_NAME_ALIASES).sort(function(a, b) {
    return b.length - a.length;
});

function normalizeMuscleName(raw) {
    const s = String(raw || "").trim().toLowerCase().replace(/[_-]+/g, " ").replace(/\s+/g, " ");
    if (!s) return "";
    if (Object.prototype.hasOwnProperty.call(MUSCLE_NAME_ALIASES, s)) return MUSCLE_NAME_ALIASES[s];
    for (let i = 0; i < _SORTED_MUSCLE_ALIAS_KEYS.length; ++i) {
        const k = _SORTED_MUSCLE_ALIAS_KEYS[i];
        if (s.indexOf(k) !== -1)
            return MUSCLE_NAME_ALIASES[k];
    }
    return s;
}

function paintMuscleSpotlightHalo(ctx, compiledList, ox, oy, scale, innerColor, outerColor, radiusScale) {
    if (!compiledList || !compiledList.length || typeof ctx.createRadialGradient !== "function")
        return;
    // Separate front (x < 36) and back (x >= 36) figure clusters so bilateral muscles get symmetric spotlights
    const clusters = [
        { minX: 1e9, minY: 1e9, maxX: -1e9, maxY: -1e9, count: 0 },
        { minX: 1e9, minY: 1e9, maxX: -1e9, maxY: -1e9, count: 0 }
    ];
    for (let p = 0; p < compiledList.length; ++p) {
        const ops = compiledList[p];
        for (let j = 0; j < ops.length; ++j) {
            const op = ops[j];
            const code = op[0];
            let x = 0;
            let y = 0;
            if (code === 0 || code === 1) {
                x = op[1];
                y = op[2];
            } else if (code === 2) {
                x = op[5];
                y = op[6];
            } else {
                continue;
            }
            const bucket = x < 36.0 ? clusters[0] : clusters[1];
            if (x < bucket.minX) bucket.minX = x;
            if (y < bucket.minY) bucket.minY = y;
            if (x > bucket.maxX) bucket.maxX = x;
            if (y > bucket.maxY) bucket.maxY = y;
            bucket.count += 1;
        }
    }
    for (let c = 0; c < clusters.length; ++c) {
        const b = clusters[c];
        if (b.count === 0) continue;
        const cx = ox + ((b.minX + b.maxX) * 0.5) * scale;
        const cy = oy + ((b.minY + b.maxY) * 0.5) * scale;
        const span = Math.max(b.maxX - b.minX, b.maxY - b.minY, 8.0) * scale;
        const rad = Math.max(6.0, span * (radiusScale || 0.32));
        const grad = ctx.createRadialGradient(cx, cy, rad * 0.08, cx, cy, rad);
        grad.addColorStop(0.0, innerColor);
        grad.addColorStop(0.55, outerColor);
        grad.addColorStop(1.0, "rgba(0, 0, 0, 0)");
        ctx.fillStyle = grad;
        ctx.beginPath();
        ctx.arc(cx, cy, rad, 0, Math.PI * 2);
        ctx.fill();
    }
}

function paintAnatomyMap(ctx, width, height, primaryList, secondaryList, palette) {
    ctx.clearRect(0, 0, width, height);
    if (width <= 4 || height <= 4) return;

    // SVG viewBox is 0 0 72 98, actual front+back body geometry spans x=0.4..68.4, y=0.5..97.5
    const vbW = 68.8;
    const vbH = 98.0;
    const scale = Math.min((width - 4) / vbW, (height - 4) / vbH);
    const ox = (width - vbW * scale) * 0.5;
    const oy = (height - vbH * scale) * 0.5;

    const primarySet = {};
    const pArr = Array.isArray(primaryList) ? primaryList : (primaryList ? [primaryList] : []);
    for (let i = 0; i < pArr.length; ++i) {
        const nm = normalizeMuscleName(pArr[i]);
        if (nm) primarySet[nm] = true;
    }

    const secondarySet = {};
    const sArr = Array.isArray(secondaryList) ? secondaryList : (secondaryList ? [secondaryList] : []);
    for (let i = 0; i < sArr.length; ++i) {
        const nm = normalizeMuscleName(sArr[i]);
        if (nm && !primarySet[nm]) secondarySet[nm] = true;
    }

    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    // 1. Base body regions (.muscle-map__body)
    traceCompiledPaths(ctx, COMPILED_BODY_PATHS, ox, oy, scale);
    ctx.fillStyle = palette.bodyFill || "#232d32";
    ctx.fill();
    ctx.lineWidth = 1.25;
    ctx.strokeStyle = palette.bodyStroke || "#556870";
    ctx.stroke();

    // 2. Inactive muscle groups first
    for (let i = 0; i < MUSCLE_KEYS.length; ++i) {
        const key = MUSCLE_KEYS[i];
        if (primarySet[key] || secondarySet[key]) continue;
        traceCompiledPaths(ctx, COMPILED_MUSCLE_GROUPS[key], ox, oy, scale);
        ctx.fillStyle = palette.muscleFill || "#2f3c42";
        ctx.fill();
        ctx.lineWidth = 1.1;
        ctx.strokeStyle = palette.muscleStroke || "#161f23";
        ctx.stroke();
    }

    // 3. Secondary muscle groups above inactive (subtle halo + balanced fill + crisp anatomical division)
    for (let i = 0; i < MUSCLE_KEYS.length; ++i) {
        const key = MUSCLE_KEYS[i];
        if (!secondarySet[key]) continue;
        const paths = COMPILED_MUSCLE_GROUPS[key];
        paintMuscleSpotlightHalo(
            ctx,
            paths,
            ox,
            oy,
            scale,
            palette.secondaryGlowInner || "rgba(224, 175, 104, 0.12)",
            palette.secondaryGlowOuter || "rgba(224, 175, 104, 0.03)",
            0.35
        );
        traceCompiledPaths(ctx, paths, ox, oy, scale);
        ctx.lineWidth = Math.max(1.4, 0.38 * scale);
        ctx.strokeStyle = palette.secondaryGlowOuter || "rgba(224, 175, 104, 0.12)";
        ctx.stroke();

        ctx.fillStyle = palette.secondaryFill || "rgba(224, 175, 104, 0.58)";
        ctx.fill();

        ctx.lineWidth = Math.max(1.05, 0.28 * scale);
        ctx.strokeStyle = palette.muscleStroke || "#161f23";
        ctx.stroke();

        ctx.lineWidth = Math.max(0.55, 0.16 * scale);
        ctx.strokeStyle = palette.secondaryRim || "rgba(224, 175, 104, 0.35)";
        ctx.stroke();
    }

    // 4. Primary muscle groups on top (.is-primary — balanced highlight + crisp anatomical definition, never blown out)
    for (let i = 0; i < MUSCLE_KEYS.length; ++i) {
        const key = MUSCLE_KEYS[i];
        if (!primarySet[key]) continue;
        const paths = COMPILED_MUSCLE_GROUPS[key];
        paintMuscleSpotlightHalo(
            ctx,
            paths,
            ox,
            oy,
            scale,
            palette.primaryGlowInner || "rgba(130, 194, 207, 0.10)",
            palette.primaryGlowOuter || "rgba(130, 194, 207, 0.02)",
            0.28
        );
        traceCompiledPaths(ctx, paths, ox, oy, scale);
        ctx.lineWidth = Math.max(1.4, 0.35 * scale);
        ctx.strokeStyle = palette.primaryGlowOuter || "rgba(130, 194, 207, 0.08)";
        ctx.stroke();

        ctx.fillStyle = palette.primaryFill || "rgba(130, 194, 207, 0.60)";
        ctx.fill();

        ctx.lineWidth = Math.max(1.15, 0.32 * scale);
        ctx.strokeStyle = palette.muscleStroke || "#161f23";
        ctx.stroke();

        ctx.lineWidth = Math.max(0.5, 0.15 * scale);
        ctx.strokeStyle = palette.primaryRim || "rgba(255, 255, 255, 0.16)";
        ctx.stroke();
    }

    // 5. FRONT & BACK labels (.muscle-map__label at x=15.85, y=97 and x=52.55, y=97)
    ctx.fillStyle = palette.labelColor || "#6e828a";
    const fontPx = Math.max(9, Math.round(2.9 * scale));
    ctx.font = "bold " + fontPx + "px monospace";
    ctx.textAlign = "center";
    ctx.textBaseline = "alphabetic";
    ctx.fillText("FRONT", ox + 15.85 * scale, oy + 96.8 * scale);
    ctx.fillText("BACK", ox + 52.55 * scale, oy + 96.8 * scale);
}

// Exact equipment SVG paths from `Exercise.css` lines 368-421 (viewBox 0 0 32 32)
const EQUIPMENT_PATHS = {
    "default": [compileSvgPath("M6 12h4v8H6zm16 0h4v8h-4zM10 14h12v4H10z")],
    "barbell": [compileSvgPath("M2 14h4v-3h3v10H6v-3H2zm28 0h-4v-3h-3v10h3v-3h4zM9 15h14v2H9z")],
    "dumbbell": [compileSvgPath("M4 12h3V9h4v5h10V9h4v3h3v8h-3v3h-4v-5H11v5H7v-3H4z")],
    "machine": [compileSvgPath("M5 3h4v26H5zm18 0h4v26h-4zM11 6h10v4H11zm1 7h8v4h-8zm0 5h8v4h-8zm0 5h8v4h-8z")],
    "kettlebells": [compileSvgPath("M11 11h10l3 0 4 17H4l4-17h3z M11 8h10v3H11z")],
    "e-z curl bar": [compileSvgPath("M2 12h4v8H2zm24 0h4v8h-4zM6 15h5l3-3 4 8 3-5h5v3h-3l-5 8-5-8-1 1H6z")],
    "other": [compileSvgPath("M10 5h12l2 5h4v17H4V10h4zm3 5h6l-1-2h-4zM8 14v9h16v-9z M14 15h4v7h-4z")],
    "body only": [compileSvgPath("M12 10h8l5 6-3 2-3-4v6l4 9h-4l-3-6-3 6H9l4-9v-6l-3 4-3-2z")],
    "cable": [compileSvgPath("M6 3h20v4H9v20H5V3z M21 13h2v9h-2zm-4 9h10v3H17z")],
    "foam roll": [compileSvgPath("m7 5 20 14-8 8L5 7z")]
};

function paintEquipmentIcon(ctx, width, height, equipmentRaw, colorStr) {
    ctx.clearRect(0, 0, width, height);
    if (width <= 2 || height <= 2) return;
    const eq = String(equipmentRaw || "body only").trim().toLowerCase().replace(/_/g, " ");
    const scale = Math.min(width, height) / 32.0;
    const ox = (width - 32.0 * scale) * 0.5;
    const oy = (height - 32.0 * scale) * 0.5;
    ctx.fillStyle = colorStr || "#82c2cf";
    ctx.strokeStyle = colorStr || "#82c2cf";

    if (eq === "body only" || eq === "none" || eq === "bodyweight") {
        traceCompiledPaths(ctx, EQUIPMENT_PATHS["body only"], ox, oy, scale);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(ox + 16 * scale, oy + 5 * scale, 3 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (eq === "cable") {
        traceCompiledPaths(ctx, EQUIPMENT_PATHS["cable"], ox, oy, scale);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(ox + 22 * scale, oy + 9 * scale, 4 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (eq === "kettlebells" || eq === "kettlebell") {
        traceCompiledPaths(ctx, [compileSvgPath("M8 11h16l4 17H4z")], ox, oy, scale);
        ctx.fill();
        ctx.lineWidth = 2.6 * scale;
        ctx.beginPath();
        ctx.arc(ox + 16 * scale, oy + 9.5 * scale, 4 * scale, Math.PI, 0, false);
        ctx.stroke();
    } else if (eq === "bands" || eq === "band") {
        ctx.lineWidth = 4.2 * scale;
        ctx.beginPath();
        ctx.arc(ox + 16 * scale, oy + 16 * scale, 10.5 * scale, 0, Math.PI * 2);
        ctx.stroke();
        traceCompiledPaths(ctx, [compileSvgPath("m7 7 4-3 14 21-4 3z")], ox, oy, scale);
        ctx.fill();
    } else if (eq === "medicine ball") {
        ctx.lineWidth = 2.5 * scale;
        ctx.beginPath();
        ctx.arc(ox + 16 * scale, oy + 16 * scale, 12 * scale, 0, Math.PI * 2);
        ctx.stroke();
        traceCompiledPaths(ctx, [compileSvgPath("M4 14h24v4H4zm10-10h4v24h-4z")], ox, oy, scale);
        ctx.fill();
    } else if (eq === "exercise ball") {
        ctx.lineWidth = 2.4 * scale;
        ctx.beginPath();
        ctx.arc(ox + 16 * scale, oy + 16 * scale, 12.5 * scale, 0, Math.PI * 2);
        ctx.stroke();
        traceCompiledPaths(ctx, [compileSvgPath("M4 10h24v2H4zm-2 5h28v2H2zm2 5h24v2H4z")], ox, oy, scale);
        ctx.fill();
    } else {
        const key = EQUIPMENT_PATHS[eq] ? eq : "default";
        traceCompiledPaths(ctx, EQUIPMENT_PATHS[key], ox, oy, scale);
        ctx.fill();
    }
}

const MINI_BODY_SILHOUETTE = [compileSvgPath("M12 9h8l3 3 4 10-3 1-4-8v11l3 18h-5l-2-14-2 14H9l3-18V15l-4 8-3-1 4-10 3-3Z")];
const MINI_MUSCLE_PATHS = {
    "abdominals": [compileSvgPath("M13 17h6v10h-6z M12 18h8v2h-8zm0 4h8v2h-8z")],
    "abductors": [compileSvgPath("M10 27h4l-1 10h-4zm8 0h4l1 10h-4z")],
    "adductors": [compileSvgPath("M13 27h3v11h-4zm3 0h3l1 11h-4z")],
    "chest": [compileSvgPath("M11 13c2-2 4-2 5 0v5c-3 0-5-1-5-5Zm10 0c-2-2-4-2-5 0v5c3 0 5-1 5-5Z")],
    "forearms": [compileSvgPath("m6 18 4 1-2 7-3-1zm20 0-4 1 2 7 3-1z")],
    "hamstrings": [compileSvgPath("M10 29h5l-1 9h-4zm7 0h5v9h-4z")],
    "lats": [compileSvgPath("M10 14h4v10l-4-3zm12 0h-4v10l4-3z")],
    "lower back": [compileSvgPath("M12 21h8v6h-8z")],
    "middle back": [compileSvgPath("m11 15 5 2 5-2-1 7-4 3-4-3z")],
    "neck": [compileSvgPath("M13 8h6v5h-6z")],
    "quadriceps": [compileSvgPath("M10 28h5l-1 10h-4zm7 0h5v10h-4z")],
    "traps": [compileSvgPath("m12 9 4 4 4-4 2 6H10z")],
    "triceps": [compileSvgPath("m7 12 4 1-2 7-3-1zm18 0-4 1 2 7 3-1z")]
};

function paintMiniMuscleIcon(ctx, width, height, muscleRaw, bodyColorStr, accentColorStr) {
    ctx.clearRect(0, 0, width, height);
    if (width <= 2 || height <= 2) return;
    const m = normalizeMuscleName(muscleRaw);
    const scale = Math.min(width / 32.0, height / 48.0);
    const ox = (width - 32.0 * scale) * 0.5;
    const oy = (height - 48.0 * scale) * 0.5;

    ctx.fillStyle = bodyColorStr || "rgba(210, 224, 230, 0.42)";
    traceCompiledPaths(ctx, MINI_BODY_SILHOUETTE, ox, oy, scale);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(ox + 16 * scale, oy + 4.5 * scale, 3.5 * scale, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = accentColorStr || "#82c2cf";
    if (m === "biceps") {
        ctx.beginPath();
        ctx.arc(ox + 8.5 * scale, oy + 16 * scale, 2.8 * scale, 0, Math.PI * 2);
        ctx.arc(ox + 23.5 * scale, oy + 16 * scale, 2.8 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (m === "calves") {
        ctx.beginPath();
        ctx.arc(ox + 11.5 * scale, oy + 40 * scale, 2.8 * scale, 0, Math.PI * 2);
        ctx.arc(ox + 20.5 * scale, oy + 40 * scale, 2.8 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (m === "glutes") {
        ctx.beginPath();
        ctx.arc(ox + 13.5 * scale, oy + 27 * scale, 3.2 * scale, 0, Math.PI * 2);
        ctx.arc(ox + 18.5 * scale, oy + 27 * scale, 3.2 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (m === "shoulders") {
        ctx.beginPath();
        ctx.arc(ox + 10 * scale, oy + 12.5 * scale, 3.5 * scale, 0, Math.PI * 2);
        ctx.arc(ox + 22 * scale, oy + 12.5 * scale, 3.5 * scale, 0, Math.PI * 2);
        ctx.fill();
    } else if (MINI_MUSCLE_PATHS[m]) {
        traceCompiledPaths(ctx, MINI_MUSCLE_PATHS[m], ox, oy, scale);
        ctx.fill();
    }
}

// ============================================================================
// Upgraded Interactive Dual-View 2D Target Muscle Renderer & Hit-Tester
// Pure vector cubic-Bezier anatomy (male & female proportions, 18 regions,
// 2.5D directional shading, subtle muscle fiber striations, zero binary assets)
// ============================================================================

var TARGET_MUSCLE_REGIONS = [
    "chest",
    "abdominals",
    "obliques",
    "shoulders",
    "biceps",
    "triceps",
    "forearms",
    "traps",
    "neck",
    "lats",
    "middle back",
    "lower back",
    "glutes",
    "quadriceps",
    "hamstrings",
    "adductors",
    "abductors",
    "calves"
];

var MUSCLE_DISPLAY_NAMES = {
    "chest": "Chest",
    "abdominals": "Abdominals",
    "obliques": "Obliques",
    "shoulders": "Shoulders",
    "biceps": "Biceps",
    "triceps": "Triceps",
    "forearms": "Forearms",
    "traps": "Traps",
    "neck": "Neck",
    "lats": "Lats",
    "middle back": "Middle Back",
    "lower back": "Lower Back",
    "glutes": "Glutes",
    "quadriceps": "Quadriceps",
    "hamstrings": "Hamstrings",
    "adductors": "Adductors",
    "abductors": "Abductors",
    "calves": "Calves"
};

const _TM2D_VB_W = 212.0;
const _TM2D_VB_H = 214.0;
const _TM2D_CX_FRONT = 54.0;
const _TM2D_CX_BACK = 158.0;

function _tmClamp(v, lo, hi) {
    return Math.max(lo, Math.min(hi, v));
}

function _tmParseColor(input, fallback) {
    const s = String(input || "").trim();
    if (!s) return fallback || { r: 120, g: 140, b: 165, a: 1.0 };
    if (s[0] === "#") {
        const hex = s.slice(1);
        if (hex.length === 3) {
            return {
                r: parseInt(hex[0] + hex[0], 16),
                g: parseInt(hex[1] + hex[1], 16),
                b: parseInt(hex[2] + hex[2], 16),
                a: 1.0
            };
        }
        if (hex.length === 6) {
            return {
                r: parseInt(hex.slice(0, 2), 16),
                g: parseInt(hex.slice(2, 4), 16),
                b: parseInt(hex.slice(4, 6), 16),
                a: 1.0
            };
        }
        if (hex.length === 8) {
            return {
                a: parseInt(hex.slice(0, 2), 16) / 255.0,
                r: parseInt(hex.slice(2, 4), 16),
                g: parseInt(hex.slice(4, 6), 16),
                b: parseInt(hex.slice(6, 8), 16)
            };
        }
    }
    const m = s.match(/rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)/i);
    if (m) {
        return {
            r: Number(m[1]),
            g: Number(m[2]),
            b: Number(m[3]),
            a: m[4] !== undefined ? Number(m[4]) : 1.0
        };
    }
    return fallback || { r: 120, g: 140, b: 165, a: 1.0 };
}

function _tmMix(c1, c2, t) {
    const k = _tmClamp(t, 0.0, 1.0);
    return {
        r: c1.r + (c2.r - c1.r) * k,
        g: c1.g + (c2.g - c1.g) * k,
        b: c1.b + (c2.b - c1.b) * k,
        a: 1.0
    };
}

function _tmRgba(c, alphaOverride) {
    const r = Math.round(_tmClamp(c.r, 0, 245));
    const g = Math.round(_tmClamp(c.g, 0, 245));
    const b = Math.round(_tmClamp(c.b, 0, 245));
    const a = _tmClamp(alphaOverride !== undefined ? alphaOverride : (c.a !== undefined ? c.a : 1.0), 0.0, 1.0);
    return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")";
}

function _tmLum(c) {
    return (0.299 * c.r + 0.587 * c.g + 0.114 * c.b) / 255.0;
}

// Convert a closed control polygon [[x, y, tension?], ...] into cubic Bezier segments
// and a flattened hit-test polygon with precomputed bounding box & centroid.
function _compileSmoothClosedShape(pts, defaultTension) {
    const n = pts.length;
    const defT = defaultTension !== undefined ? defaultTension : 0.85;
    const segs = [];
    const poly = [];
    let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
    let sumX = 0, sumY = 0;

    for (let i = 0; i < n; ++i) {
        const p0 = pts[(i - 1 + n) % n];
        const p1 = pts[i];
        const p2 = pts[(i + 1) % n];
        const p3 = pts[(i + 2) % n];
        const t1 = p1.length >= 3 ? p1[2] : defT;
        const t2 = p2.length >= 3 ? p2[2] : defT;
        const cp1x = p1[0] + (p2[0] - p0[0]) * (t1 / 6.0);
        const cp1y = p1[1] + (p2[1] - p0[1]) * (t1 / 6.0);
        const cp2x = p2[0] - (p3[0] - p1[0]) * (t2 / 6.0);
        const cp2y = p2[1] - (p3[1] - p1[1]) * (t2 / 6.0);
        segs.push([cp1x, cp1y, cp2x, cp2y, p2[0], p2[1]]);

        const steps = 6;
        for (let s = 0; s < steps; ++s) {
            const u = s / steps;
            const mu = 1.0 - u;
            const mu2 = mu * mu;
            const mu3 = mu2 * mu;
            const u2 = u * u;
            const u3 = u2 * u;
            const sx = mu3 * p1[0] + 3 * mu2 * u * cp1x + 3 * mu * u2 * cp2x + u3 * p2[0];
            const sy = mu3 * p1[1] + 3 * mu2 * u * cp1y + 3 * mu * u2 * cp2y + u3 * p2[1];
            poly.push([sx, sy]);
            if (sx < minX) minX = sx;
            if (sy < minY) minY = sy;
            if (sx > maxX) maxX = sx;
            if (sy > maxY) maxY = sy;
            sumX += sx;
            sumY += sy;
        }
    }

    const cnt = poly.length || 1;
    return {
        startX: pts[0][0],
        startY: pts[0][1],
        segs: segs,
        poly: poly,
        minX: minX,
        minY: minY,
        maxX: maxX,
        maxY: maxY,
        cx: sumX / cnt,
        cy: sumY / cnt
    };
}

function _traceSmoothShape(ctx, shape, ox, oy, scale) {
    ctx.beginPath();
    ctx.moveTo(ox + shape.startX * scale, oy + shape.startY * scale);
    const segs = shape.segs;
    for (let i = 0; i < segs.length; ++i) {
        const g = segs[i];
        ctx.bezierCurveTo(
            ox + g[0] * scale, oy + g[1] * scale,
            ox + g[2] * scale, oy + g[3] * scale,
            ox + g[4] * scale, oy + g[5] * scale
        );
    }
    ctx.closePath();
}

function _mirrorHalfSilhouette(cx, halfPts) {
    // halfPts starts at top centerline (dx=0) and ends at bottom centerline (dx=0).
    const full = [];
    for (let i = 0; i < halfPts.length; ++i) {
        const p = halfPts[i];
        full.push(p.length >= 3 ? [cx + p[0], p[1], p[2]] : [cx + p[0], p[1]]);
    }
    for (let i = halfPts.length - 2; i >= 1; --i) {
        const p = halfPts[i];
        full.push(p.length >= 3 ? [cx - p[0], p[1], p[2]] : [cx - p[0], p[1]]);
    }
    return full;
}

function _buildBilateralLobes(cx, halfPoly, tension, fiberAngle) {
    const rightPts = [];
    const leftPts = [];
    for (let i = 0; i < halfPoly.length; ++i) {
        const p = halfPoly[i];
        rightPts.push(p.length >= 3 ? [cx + p[0], p[1], p[2]] : [cx + p[0], p[1]]);
    }
    for (let i = halfPoly.length - 1; i >= 0; --i) {
        const p = halfPoly[i];
        leftPts.push(p.length >= 3 ? [cx - p[0], p[1], p[2]] : [cx - p[0], p[1]]);
    }
    const rShape = _compileSmoothClosedShape(rightPts, tension);
    const lShape = _compileSmoothClosedShape(leftPts, tension);
    rShape.fiberAngle = fiberAngle !== undefined ? fiberAngle : 0.0;
    lShape.fiberAngle = fiberAngle !== undefined ? (Math.PI - fiberAngle) : 0.0;
    return [rShape, lShape];
}

function _buildCenterShape(cx, halfPts, tension, fiberAngle) {
    const shape = _compileSmoothClosedShape(_mirrorHalfSilhouette(cx, halfPts), tension);
    shape.fiberAngle = fiberAngle !== undefined ? fiberAngle : 0.0;
    return [shape];
}

function _buildBodyHalfContour(isFemale) {
    if (isFemale) {
        return [
            [0.0, 8.2, 0.92],
            [3.5, 9.2, 0.92],
            [5.8, 13.6, 0.92],
            [5.7, 19.6, 0.85],
            [4.3, 24.4, 0.75],
            [2.4, 27.6, 0.65],
            [3.2, 28.4, 0.35],
            [3.6, 32.0, 0.75],
            [5.4, 35.0, 0.75],
            [11.6, 37.8, 0.85],
            [18.2, 40.6, 0.9],
            [21.4, 46.8, 0.9],
            [23.2, 59.5, 0.85],
            [25.0, 73.2, 0.8],
            [27.4, 83.2, 0.85],
            [29.8, 101.6, 0.75],
            [32.4, 108.0, 0.8],
            [31.8, 116.4, 0.65],
            [29.2, 115.6, 0.55],
            [27.0, 109.6, 0.45],
            [26.6, 102.0, 0.6],
            [22.8, 86.2, 0.8],
            [19.4, 73.6, 0.75],
            [16.8, 61.5, 0.8],
            [15.4, 53.6, 0.25],
            [14.6, 61.8, 0.85],
            [11.4, 75.2, 0.92],
            [15.6, 85.4, 0.9],
            [18.8, 96.4, 0.92],
            [18.6, 110.2, 0.9],
            [15.4, 130.0, 0.88],
            [12.6, 145.5, 0.8],
            [13.4, 160.2, 0.9],
            [11.0, 174.5, 0.85],
            [9.8, 183.6, 0.65],
            [12.4, 190.4, 0.65],
            [10.2, 192.8, 0.6],
            [6.8, 192.0, 0.6],
            [5.8, 186.6, 0.6],
            [6.0, 182.6, 0.65],
            [5.2, 173.2, 0.8],
            [4.4, 161.2, 0.88],
            [5.4, 145.5, 0.78],
            [4.2, 131.0, 0.85],
            [2.4, 114.2, 0.85],
            [1.1, 103.0, 0.3],
            [0.0, 102.0, 0.3]
        ];
    }
    return [
        [0.0, 7.6, 0.92],
        [3.9, 8.7, 0.92],
        [6.4, 13.4, 0.92],
        [6.4, 19.6, 0.85],
        [5.2, 24.8, 0.72],
        [3.0, 27.9, 0.6],
        [3.9, 28.6, 0.35],
        [4.4, 32.0, 0.75],
        [6.6, 34.8, 0.75],
        [14.4, 37.6, 0.85],
        [22.4, 40.6, 0.9],
        [26.2, 47.4, 0.9],
        [28.2, 60.2, 0.85],
        [29.8, 73.6, 0.8],
        [32.8, 83.4, 0.85],
        [35.2, 101.8, 0.75],
        [38.4, 108.4, 0.8],
        [37.8, 117.0, 0.65],
        [34.6, 116.2, 0.55],
        [32.0, 110.2, 0.45],
        [31.4, 102.4, 0.6],
        [26.8, 86.2, 0.8],
        [23.2, 74.0, 0.75],
        [20.4, 61.8, 0.8],
        [18.6, 53.6, 0.25],
        [17.6, 61.6, 0.85],
        [14.2, 76.2, 0.9],
        [15.6, 86.2, 0.88],
        [17.0, 96.4, 0.9],
        [17.4, 111.0, 0.9],
        [15.2, 130.4, 0.88],
        [13.2, 145.6, 0.8],
        [14.2, 160.4, 0.9],
        [11.8, 174.2, 0.85],
        [10.6, 183.6, 0.65],
        [13.6, 190.4, 0.65],
        [11.2, 192.8, 0.6],
        [7.4, 192.2, 0.6],
        [6.2, 186.6, 0.6],
        [6.4, 182.6, 0.65],
        [5.4, 173.2, 0.8],
        [4.2, 161.2, 0.88],
        [5.6, 145.6, 0.78],
        [4.4, 131.2, 0.85],
        [2.6, 114.4, 0.85],
        [1.2, 102.4, 0.3],
        [0.0, 101.2, 0.3]
    ];
}

function _buildTargetMuscleGeometry(gender) {
    const isF = String(gender || "").toLowerCase() === "female";
    const f = _TM2D_CX_FRONT;
    const b = _TM2D_CX_BACK;
    const halfContour = _buildBodyHalfContour(isF);

    const bodyFront = _compileSmoothClosedShape(_mirrorHalfSilhouette(f, halfContour), 0.85);
    const bodyBack = _compileSmoothClosedShape(_mirrorHalfSilhouette(b, halfContour), 0.85);

    const muscles = [];
    function add(muscleKey, side, shapes) {
        for (let i = 0; i < shapes.length; ++i) {
            muscles.push({
                muscleKey: muscleKey,
                side: side,
                shape: shapes[i]
            });
        }
    }

    // ── FRONT MUSCLES (cx = 62) ──
    // 1. Neck (sternocleidomastoid V-bands)
    add("neck", "front", _buildBilateralLobes(f, isF
        ? [[1.2, 28.6], [3.3, 29.2], [4.1, 35.4], [1.4, 37.8], [0.5, 34.4]]
        : [[1.3, 28.8], [4.1, 29.4], [5.1, 35.6], [1.6, 38.2], [0.6, 34.6]],
        0.75, 1.35));

    // 2. Traps (upper trapezius collar slopes)
    add("traps", "front", _buildBilateralLobes(f, isF
        ? [[4.3, 33.4], [6.4, 35.8], [13.2, 38.6], [11.6, 40.8], [4.9, 37.6]]
        : [[5.2, 33.0], [7.8, 35.6], [16.0, 38.4], [14.0, 41.0], [5.8, 37.8]],
        0.78, 0.42));

    // 3. Shoulders (anterior & lateral deltoids)
    add("shoulders", "front", _buildBilateralLobes(f, isF
        ? [[13.2, 39.2], [18.4, 41.2], [21.0, 46.8], [20.4, 53.0], [16.6, 51.6], [14.6, 45.2]]
        : [[15.8, 39.0], [22.2, 41.0], [25.6, 47.0], [24.8, 54.4], [20.2, 52.6], [17.4, 45.4]],
        0.85, 0.95));

    // 4. Chest (pectoralis major lobes)
    add("chest", "front", _buildBilateralLobes(f, isF
        ? [[1.0, 41.6], [9.2, 41.4], [14.6, 44.0], [14.8, 51.4], [10.4, 54.8], [1.6, 53.8], [0.8, 47.8]]
        : [[1.0, 41.4], [11.4, 41.2], [17.6, 43.8], [17.6, 52.8], [12.4, 56.6], [1.6, 55.6], [0.8, 48.2]],
        0.82, -0.18));

    // 5. Biceps (upper arm front)
    add("biceps", "front", _buildBilateralLobes(f, isF
        ? [[17.2, 53.2], [21.4, 54.6], [23.4, 63.8], [22.4, 72.2], [19.4, 71.8], [17.0, 62.6]]
        : [[20.8, 54.2], [25.8, 55.6], [28.2, 64.4], [27.0, 72.8], [23.2, 72.2], [20.4, 62.8]],
        0.88, 1.42));

    // 6. Forearms (brachioradialis & flexors)
    add("forearms", "front", _buildBilateralLobes(f, isF
        ? [[20.8, 75.2], [24.6, 76.2], [26.6, 84.4], [28.4, 98.4], [26.6, 98.8], [23.2, 86.6]]
        : [[24.4, 75.4], [29.2, 76.6], [31.6, 84.8], [33.6, 98.4], [31.4, 98.8], [27.0, 86.6]],
        0.82, 1.38));

    // 7. Abdominals (3 sculpted rectus abdominis pairs + tapered lower V-abs)
    const abW = isF ? 4.8 : 5.8;
    const abG = 0.7;
    add("abdominals", "front", _buildBilateralLobes(f, [[abG, 57.6], [abW, 57.8], [abW - 0.2, 63.4], [abG, 63.6]], 0.65, 1.57));
    add("abdominals", "front", _buildBilateralLobes(f, [[abG, 65.0], [abW - 0.1, 65.0], [abW - 0.4, 71.0], [abG, 71.2]], 0.65, 1.57));
    add("abdominals", "front", _buildBilateralLobes(f, [[abG, 72.6], [abW - 0.4, 72.6], [abW - 0.9, 78.6], [abG, 78.8]], 0.65, 1.57));
    add("abdominals", "front", _buildCenterShape(f, [[0.0, 80.2], [abW - 1.1, 80.4], [abW - 2.4, 88.2], [0.0, 93.4]], 0.72, 1.57));

    // 8. Obliques (external oblique & serratus flank ribbons)
    add("obliques", "front", _buildBilateralLobes(f, isF
        ? [[6.4, 56.8], [13.0, 56.2], [13.0, 64.5], [10.4, 75.4], [11.8, 83.2], [7.2, 86.4], [5.8, 76.2]]
        : [[7.4, 58.2], [16.0, 56.8], [16.0, 64.8], [13.1, 76.0], [14.0, 84.4], [8.2, 87.8], [6.8, 76.4]],
        0.82, 1.15));

    // 9. Abductors (front upper-outer hip / TFL crescents)
    add("abductors", "front", _buildBilateralLobes(f, isF
        ? [[12.8, 86.2], [15.8, 86.8], [18.1, 96.0], [17.8, 102.8], [14.2, 100.8], [12.0, 93.2]]
        : [[12.6, 86.8], [15.2, 87.4], [16.5, 96.2], [16.4, 102.6], [13.4, 100.4], [11.6, 93.4]],
        0.85, 1.4));

    // 10. Adductors (front inner-thigh wedges)
    add("adductors", "front", _buildBilateralLobes(f, isF
        ? [[1.8, 99.4], [6.2, 100.8], [7.2, 114.0], [5.6, 126.4], [3.6, 125.6], [2.4, 112.4]]
        : [[1.9, 98.8], [6.6, 100.2], [7.6, 113.8], [6.0, 126.2], [3.9, 125.4], [2.6, 112.2]],
        0.82, 1.48));

    // 11. Quadriceps (vastus lateralis + rectus femoris + vastus medialis teardrop)
    add("quadriceps", "front", _buildBilateralLobes(f, isF
        ? [[11.6, 101.6], [17.2, 103.6], [17.4, 116.8], [14.8, 134.8], [11.4, 136.4], [10.8, 121.0]]
        : [[11.4, 101.2], [16.4, 103.4], [16.6, 117.0], [14.6, 135.4], [11.4, 136.8], [10.8, 120.8]],
        0.85, 1.62));
    add("quadriceps", "front", _buildBilateralLobes(f, isF
        ? [[7.4, 99.6], [11.4, 101.0], [11.4, 124.0], [9.4, 137.4], [6.8, 134.8], [7.6, 116.0]]
        : [[7.6, 99.2], [11.6, 100.8], [11.6, 124.2], [9.6, 137.6], [7.0, 134.6], [7.8, 115.8]],
        0.85, 1.57));
    add("quadriceps", "front", _buildBilateralLobes(f, isF
        ? [[5.8, 124.4], [8.8, 126.0], [8.6, 139.2], [5.6, 139.0], [4.8, 132.4]]
        : [[6.0, 124.0], [9.2, 125.6], [9.0, 139.6], [5.8, 139.2], [4.9, 132.2]],
        0.85, 1.45));

    // 12. Calves (front-visible tibialis/gastroc side contours)
    add("calves", "front", _buildBilateralLobes(f, isF
        ? [[8.6, 152.6], [12.4, 155.4], [12.6, 165.4], [10.4, 178.4], [8.2, 178.0], [8.4, 164.0]]
        : [[9.0, 152.4], [13.4, 155.2], [13.5, 165.8], [11.2, 178.6], [8.6, 178.2], [8.8, 164.2]],
        0.85, 1.57));
    add("calves", "front", _buildBilateralLobes(f, isF
        ? [[5.2, 154.0], [7.8, 154.6], [7.6, 169.0], [5.6, 173.4], [4.8, 162.8]]
        : [[5.1, 153.8], [8.0, 154.4], [7.8, 169.4], [5.8, 173.8], [4.6, 162.6]],
        0.85, 1.57));

    // ── BACK MUSCLES (cx = 158) ──
    // 1. Neck (posterior cervical splenius)
    add("neck", "back", _buildBilateralLobes(b, isF
        ? [[0.6, 28.0], [2.8, 28.4], [3.5, 33.4], [0.7, 34.0]]
        : [[0.7, 28.2], [3.5, 28.6], [4.3, 33.4], [0.8, 34.0]],
        0.72, 1.57));

    // 2. Traps (upper + mid trapezius diamond hood)
    add("traps", "back", _buildCenterShape(b, isF
        ? [[0.0, 33.6], [5.4, 35.0], [13.4, 38.6], [11.4, 42.4], [5.8, 48.2], [2.4, 55.6], [0.0, 57.4]]
        : [[0.0, 33.4], [6.6, 34.8], [16.2, 38.4], [13.8, 42.8], [7.0, 49.0], [2.8, 56.8], [0.0, 58.6]],
        0.78, 0.55));

    // 3. Shoulders (posterior & lateral deltoids)
    add("shoulders", "back", _buildBilateralLobes(b, isF
        ? [[13.2, 39.2], [18.4, 41.2], [21.0, 47.0], [20.2, 53.4], [15.4, 51.4], [13.2, 45.2]]
        : [[15.8, 39.0], [22.2, 41.0], [25.6, 47.2], [24.6, 54.6], [18.6, 52.2], [15.8, 45.4]],
        0.85, -0.85));

    // 4. Middle Back (rhomboids, infraspinatus & mid-back sculpt)
    add("middle back", "back", _buildBilateralLobes(b, isF
        ? [[5.2, 45.2], [12.4, 43.2], [14.4, 50.8], [10.4, 58.8], [3.0, 61.6], [2.2, 54.8]]
        : [[6.0, 45.4], [14.8, 43.0], [17.4, 51.0], [12.4, 59.6], [3.4, 62.6], [2.4, 55.4]],
        0.82, -0.32));

    // 5. Lats (broad V-tapered latissimus dorsi wings)
    add("lats", "back", _buildBilateralLobes(b, isF
        ? [[12.0, 53.0], [13.9, 55.6], [12.4, 65.4], [10.0, 74.6], [5.6, 73.6], [4.2, 63.2]]
        : [[14.8, 52.8], [17.1, 55.6], [15.8, 66.0], [12.9, 75.6], [6.6, 74.4], [4.8, 63.6]],
        0.82, 0.72));

    // 6. Triceps (horseshoe lateral + long head on back of upper arm)
    add("triceps", "back", _buildBilateralLobes(b, isF
        ? [[17.2, 53.0], [21.6, 54.4], [23.6, 63.6], [22.6, 72.8], [19.4, 72.4], [16.8, 62.4]]
        : [[20.8, 54.0], [26.0, 55.4], [28.4, 64.2], [27.2, 73.2], [23.2, 72.8], [20.2, 62.6]],
        0.88, 1.42));

    // 7. Forearms (posterior extensors)
    add("forearms", "back", _buildBilateralLobes(b, isF
        ? [[20.8, 75.2], [24.6, 76.2], [26.6, 84.4], [28.4, 98.4], [26.6, 98.8], [23.2, 86.6]]
        : [[24.4, 75.4], [29.2, 76.6], [31.6, 84.8], [33.6, 98.4], [31.4, 98.8], [27.0, 86.6]],
        0.82, 1.38));

    // 8. Lower Back (erector spinae lumbar columns)
    add("lower back", "back", _buildBilateralLobes(b, isF
        ? [[1.1, 65.4], [5.4, 67.0], [8.8, 75.8], [8.0, 84.8], [1.4, 86.4], [0.9, 76.0]]
        : [[1.2, 65.6], [6.4, 67.2], [10.4, 76.2], [9.4, 85.4], [1.5, 86.8], [1.0, 76.2]],
        0.82, 1.52));

    // 9. Abductors (posterior upper-outer gluteus medius)
    add("abductors", "back", _buildBilateralLobes(b, isF
        ? [[9.6, 84.6], [15.4, 86.2], [17.8, 93.8], [15.8, 96.4], [10.8, 90.8]]
        : [[10.4, 85.2], [15.2, 86.8], [16.6, 94.2], [14.8, 96.4], [10.8, 91.2]],
        0.85, 0.55));

    // 10. Glutes (gluteus maximus rounded hemispheres)
    add("glutes", "back", _buildBilateralLobes(b, isF
        ? [[1.0, 88.2], [9.8, 88.8], [17.2, 95.8], [16.2, 105.0], [9.6, 108.4], [1.4, 103.8], [0.9, 96.0]]
        : [[1.0, 88.4], [9.8, 88.8], [15.8, 95.6], [14.8, 104.2], [9.0, 107.2], [1.5, 103.0], [0.9, 96.0]],
        0.9, 0.35));

    // 11. Adductors (posterior inner-thigh strips)
    add("adductors", "back", _buildBilateralLobes(b, isF
        ? [[2.5, 106.4], [5.8, 108.4], [6.4, 121.0], [5.0, 130.6], [4.2, 129.6], [3.1, 116.8]]
        : [[2.6, 105.6], [6.0, 107.8], [6.6, 120.8], [5.2, 130.4], [4.4, 129.4], [3.3, 116.4]],
        0.78, 1.48));

    // 12. Hamstrings (paired biceps femoris outer + semitendinosus inner)
    add("hamstrings", "back", _buildBilateralLobes(b, isF
        ? [[11.0, 109.4], [16.8, 108.2], [16.8, 122.4], [13.8, 139.6], [10.6, 139.8], [10.4, 123.6]]
        : [[10.8, 108.6], [16.0, 107.6], [16.0, 122.6], [13.8, 139.8], [10.6, 140.0], [10.4, 123.8]],
        0.86, 1.6));
    add("hamstrings", "back", _buildBilateralLobes(b, isF
        ? [[6.4, 109.8], [10.2, 110.2], [10.0, 127.0], [8.6, 140.6], [5.6, 139.4], [6.0, 123.6]]
        : [[6.6, 109.2], [10.2, 109.6], [10.0, 127.2], [8.8, 140.8], [5.8, 139.4], [6.2, 123.6]],
        0.86, 1.54));

    // 13. Calves (sculpted twin-head gastrocnemius + lower soleus taper)
    add("calves", "back", _buildBilateralLobes(b, isF
        ? [[8.8, 151.6], [12.4, 154.6], [12.8, 163.8], [10.2, 171.8], [8.2, 169.4], [8.2, 158.8]]
        : [[9.2, 151.4], [13.4, 154.6], [13.8, 164.2], [10.8, 172.4], [8.6, 169.8], [8.6, 158.8]],
        0.88, 1.62));
    add("calves", "back", _buildBilateralLobes(b, isF
        ? [[5.2, 152.2], [8.2, 154.4], [8.2, 168.4], [6.2, 171.6], [4.6, 162.8]]
        : [[5.1, 152.0], [8.4, 154.4], [8.4, 169.0], [6.4, 172.2], [4.4, 162.8]],
        0.88, 1.52));
    add("calves", "back", _buildBilateralLobes(b, isF
        ? [[6.0, 171.8], [10.2, 172.0], [9.4, 180.6], [6.8, 180.6]]
        : [[6.2, 172.2], [10.8, 172.4], [10.0, 181.0], [7.0, 181.0]],
        0.78, 1.57));

    return {
        gender: isF ? "female" : "male",
        bodyFront: bodyFront,
        bodyBack: bodyBack,
        muscles: muscles
    };
}

const _TARGET_MUSCLE_GEOMETRY_CACHE = {};

function getTargetMuscleGeometry(gender) {
    const g = String(gender || "").toLowerCase() === "female" ? "female" : "male";
    if (!_TARGET_MUSCLE_GEOMETRY_CACHE[g])
        _TARGET_MUSCLE_GEOMETRY_CACHE[g] = _buildTargetMuscleGeometry(g);
    return _TARGET_MUSCLE_GEOMETRY_CACHE[g];
}

function _computeTargetMuscleLayout(width, height) {
    const padX = Math.max(6.0, Math.min(14.0, width * 0.035));
    const padY = Math.max(4.0, Math.min(10.0, height * 0.025));
    const availW = Math.max(20.0, width - padX * 2.0);
    const availH = Math.max(20.0, height - padY * 2.0);
    const scale = Math.min(availW / _TM2D_VB_W, availH / _TM2D_VB_H);
    const ox = (width - _TM2D_VB_W * scale) * 0.5;
    const oy = (height - _TM2D_VB_H * scale) * 0.5;
    return { ox: ox, oy: oy, scale: scale };
}

function _pointInPolygon(px, py, poly) {
    let inside = false;
    for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
        const xi = poly[i][0], yi = poly[i][1];
        const xj = poly[j][0], yj = poly[j][1];
        const intersect = ((yi > py) !== (yj > py))
            && (px < ((xj - xi) * (py - yi)) / ((yj - yi) || 1e-9) + xi);
        if (intersect)
            inside = !inside;
    }
    return inside;
}

function _distToPolySq(px, py, poly) {
    let best = 1e9;
    for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
        const ax = poly[j][0], ay = poly[j][1];
        const bx = poly[i][0], by = poly[i][1];
        const dx = bx - ax, dy = by - ay;
        const lenSq = dx * dx + dy * dy;
        let t = lenSq > 1e-9 ? ((px - ax) * dx + (py - ay) * dy) / lenSq : 0.0;
        t = _tmClamp(t, 0.0, 1.0);
        const qx = ax + t * dx;
        const qy = ay + t * dy;
        const dSq = (px - qx) * (px - qx) + (py - qy) * (py - qy);
        if (dSq < best)
            best = dSq;
    }
    return best;
}

function _buildMuscleRoleSets(primaryList, secondaryList) {
    const primarySet = {};
    const pArr = Array.isArray(primaryList) ? primaryList : (primaryList ? String(primaryList).split(",") : []);
    for (let i = 0; i < pArr.length; ++i) {
        const nm = normalizeMuscleName(pArr[i]);
        if (nm) primarySet[nm] = true;
    }
    const secondarySet = {};
    const sArr = Array.isArray(secondaryList) ? secondaryList : (secondaryList ? String(secondaryList).split(",") : []);
    for (let i = 0; i < sArr.length; ++i) {
        const nm = normalizeMuscleName(sArr[i]);
        if (nm && !primarySet[nm]) secondarySet[nm] = true;
    }
    return { primarySet: primarySet, secondarySet: secondarySet };
}

function hitTestTargetMuscle2D(x, y, width, height, opts) {
    if (width <= 8 || height <= 8)
        return null;
    const o = opts || {};
    const geom = getTargetMuscleGeometry(o.gender);
    const lay = _computeTargetMuscleLayout(width, height);
    if (lay.scale <= 0.01)
        return null;
    const vx = (Number(x) - lay.ox) / lay.scale;
    const vy = (Number(y) - lay.oy) / lay.scale;
    if (vx < 0 || vx > _TM2D_VB_W || vy < 0 || vy > _TM2D_VB_H)
        return null;

    const roles = _buildMuscleRoleSets(o.primaryMuscles, o.secondaryMuscles);
    const list = geom.muscles;
    let exactHit = null;
    let nearHit = null;
    let nearDistSq = 2.0 * 2.0; // 2 logical unit tolerance for slim muscles (neck/forearms)

    for (let i = list.length - 1; i >= 0; --i) {
        const m = list[i];
        const s = m.shape;
        if (vx >= s.minX && vx <= s.maxX && vy >= s.minY && vy <= s.maxY) {
            if (_pointInPolygon(vx, vy, s.poly)) {
                exactHit = m;
                break;
            }
        }
        if (vx >= s.minX - 2.2 && vx <= s.maxX + 2.2 && vy >= s.minY - 2.2 && vy <= s.maxY + 2.2) {
            const dSq = _distToPolySq(vx, vy, s.poly);
            if (dSq < nearDistSq) {
                nearDistSq = dSq;
                nearHit = m;
            }
        }
    }

    const chosen = exactHit || nearHit;
    if (!chosen)
        return null;

    const mk = chosen.muscleKey;
    const role = roles.primarySet[mk]
        ? "primary"
        : (roles.secondarySet[mk] ? "secondary" : "inactive");
    return {
        muscleKey: mk,
        displayName: MUSCLE_DISPLAY_NAMES[mk] || (mk.charAt(0).toUpperCase() + mk.slice(1)),
        side: chosen.side,
        role: role,
        anchorX: lay.ox + chosen.shape.cx * lay.scale,
        anchorY: lay.oy + chosen.shape.minY * lay.scale
    };
}

function _paintRoundedPill(ctx, x, y, w, h, r) {
    const rad = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
    ctx.beginPath();
    ctx.moveTo(x + rad, y);
    ctx.lineTo(x + w - rad, y);
    ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
    ctx.lineTo(x + w, y + h - rad);
    ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
    ctx.lineTo(x + rad, y + h);
    ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
    ctx.lineTo(x, y + rad);
    ctx.quadraticCurveTo(x, y, x + rad, y);
    ctx.closePath();
}

function _paintMuscleStriations(ctx, shape, ox, oy, scale, litCol, shadeCol) {
    const spanX = (shape.maxX - shape.minX) * scale;
    const spanY = (shape.maxY - shape.minY) * scale;
    const maxSpan = Math.max(spanX, spanY);
    if (maxSpan < 8.0)
        return;
    const cx = ox + shape.cx * scale;
    const cy = oy + shape.cy * scale;
    const ang = shape.fiberAngle || 0.0;
    const cosA = Math.cos(ang);
    const sinA = Math.sin(ang);
    const perpX = -sinA;
    const perpY = cosA;
    const halfLen = maxSpan * 0.58;
    const step = Math.max(2.6, Math.min(5.0, Math.min(spanX, spanY) * 0.24));

    ctx.save();
    _traceSmoothShape(ctx, shape, ox, oy, scale);
    ctx.clip();
    ctx.lineCap = "round";
    for (let k = -2; k <= 2; ++k) {
        const off = k * step;
        const bx = cx + perpX * off;
        const by = cy + perpY * off;
        const x0 = bx - cosA * halfLen;
        const y0 = by - sinA * halfLen;
        const x1 = bx + cosA * halfLen;
        const y1 = by + sinA * halfLen;
        ctx.beginPath();
        ctx.moveTo(x0, y0);
        ctx.quadraticCurveTo(bx + perpX * (step * 0.14), by + perpY * (step * 0.14), x1, y1);
        ctx.lineWidth = Math.max(0.55, 0.42 * scale);
        ctx.strokeStyle = k % 2 === 0 ? litCol : shadeCol;
        ctx.stroke();
    }
    ctx.restore();
}

function _paintAnatomicalLandmarks(ctx, cx, isBack, isFemale, ox, oy, scale, lineCol, shadowCol) {
    ctx.save();
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    ctx.lineWidth = Math.max(0.65, 0.55 * scale);
    ctx.strokeStyle = lineCol;

    if (!isBack) {
        // Subtle collarbones (clavicles)
        const clavOuter = isFemale ? 13.6 : 16.4;
        ctx.beginPath();
        ctx.moveTo(ox + (cx - 1.8) * scale, oy + 38.6 * scale);
        ctx.quadraticCurveTo(ox + (cx - clavOuter * 0.5) * scale, oy + 37.6 * scale, ox + (cx - clavOuter) * scale, oy + 40.0 * scale);
        ctx.moveTo(ox + (cx + 1.8) * scale, oy + 38.6 * scale);
        ctx.quadraticCurveTo(ox + (cx + clavOuter * 0.5) * scale, oy + 37.6 * scale, ox + (cx + clavOuter) * scale, oy + 40.0 * scale);
        ctx.stroke();

        // Subtle sternum & linea alba center line
        ctx.beginPath();
        ctx.moveTo(ox + cx * scale, oy + 40.8 * scale);
        ctx.lineTo(ox + cx * scale, oy + 80.5 * scale);
        ctx.strokeStyle = shadowCol;
        ctx.stroke();

        // Subtle kneecap contour arcs
        ctx.strokeStyle = lineCol;
        for (let s = -1; s <= 1; s += 2) {
            const kx = cx + s * 9.0;
            ctx.beginPath();
            ctx.arc(ox + kx * scale, oy + 145.4 * scale, 2.5 * scale, Math.PI * 0.18, Math.PI * 0.82);
            ctx.stroke();
        }
    } else {
        // Subtle spinal furrow midline
        ctx.beginPath();
        ctx.moveTo(ox + cx * scale, oy + 35.0 * scale);
        ctx.lineTo(ox + cx * scale, oy + 87.2 * scale);
        ctx.strokeStyle = shadowCol;
        ctx.stroke();

        // Subtle popliteal (back-of-knee) crease & Achilles tendon taper
        ctx.strokeStyle = lineCol;
        for (let s = -1; s <= 1; s += 2) {
            const kx = cx + s * 9.0;
            ctx.beginPath();
            ctx.moveTo(ox + (kx - 2.4) * scale, oy + 145.6 * scale);
            ctx.quadraticCurveTo(ox + kx * scale, oy + 144.6 * scale, ox + (kx + 2.4) * scale, oy + 145.6 * scale);
            ctx.stroke();

            ctx.beginPath();
            ctx.moveTo(ox + (cx + s * 8.4) * scale, oy + 178.0 * scale);
            ctx.lineTo(ox + (cx + s * 8.4) * scale, oy + 185.6 * scale);
            ctx.stroke();
        }
    }
    ctx.restore();
}

function paintTargetMuscle2D(ctx, width, height, opts) {
    ctx.clearRect(0, 0, width, height);
    if (width <= 8 || height <= 8)
        return null;

    const o = opts || {};
    const geom = getTargetMuscleGeometry(o.gender);
    const lay = _computeTargetMuscleLayout(width, height);
    const ox = lay.ox;
    const oy = lay.oy;
    const scale = lay.scale;

    const colSurface = _tmParseColor(o.surfaceColor, { r: 26, g: 31, b: 42, a: 1.0 });
    const colText = _tmParseColor(o.textColor, { r: 226, g: 232, b: 240, a: 1.0 });
    const colSubtext = _tmParseColor(o.subtextColor, { r: 148, g: 163, b: 184, a: 1.0 });
    const colPrimary = _tmParseColor(o.primaryColor, { r: 88, g: 168, b: 228, a: 1.0 });
    const colSecondary = _tmParseColor(o.secondaryColor, { r: 224, g: 175, b: 104, a: 1.0 });
    const colBorder = _tmParseColor(o.borderColor, { r: 64, g: 76, b: 96, a: 1.0 });
    const isDark = _tmLum(colSurface) < 0.48;

    const whiteRgb = { r: 242, g: 245, b: 250, a: 1.0 };
    const darkRgb = { r: 14, g: 18, b: 26, a: 1.0 };

    const bodyBase = _tmMix(colSurface, colText, isDark ? 0.14 : 0.11);
    const bodyLit = _tmMix(bodyBase, whiteRgb, isDark ? 0.16 : 0.34);
    const bodyShade = _tmMix(bodyBase, darkRgb, isDark ? 0.34 : 0.14);
    const bodyOutline = _tmMix(colSurface, colText, isDark ? 0.34 : 0.40);

    const inactiveBase = _tmMix(bodyBase, colText, isDark ? 0.11 : 0.10);
    const inactiveLit = _tmMix(inactiveBase, whiteRgb, isDark ? 0.12 : 0.24);
    const inactiveShade = _tmMix(inactiveBase, darkRgb, isDark ? 0.22 : 0.12);
    const inactiveStroke = isDark ? "rgba(8,12,18,0.34)" : "rgba(24,32,46,0.16)";

    const roles = _buildMuscleRoleSets(o.primaryMuscles, o.secondaryMuscles);
    const hoveredKey = normalizeMuscleName(o.hoveredMuscle || "");
    const selectedKey = normalizeMuscleName(o.selectedMuscle || "");

    ctx.save();
    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    // 1. Subtle ground contact shadows under Front & Back figures
    if (typeof ctx.createRadialGradient === "function") {
        const centers = [_TM2D_CX_FRONT, _TM2D_CX_BACK];
        for (let ci = 0; ci < centers.length; ++ci) {
            const gx = ox + centers[ci] * scale;
            const gy = oy + 194.8 * scale;
            const rx = 27.0 * scale;
            const ry = 3.4 * scale;
            ctx.save();
            ctx.translate(gx, gy);
            ctx.scale(1.0, ry / Math.max(0.1, rx));
            const sGrad = ctx.createRadialGradient(0, 0, rx * 0.08, 0, 0, rx);
            sGrad.addColorStop(0.0, isDark ? "rgba(0,0,0,0.34)" : "rgba(18,24,38,0.16)");
            sGrad.addColorStop(0.65, isDark ? "rgba(0,0,0,0.12)" : "rgba(18,24,38,0.05)");
            sGrad.addColorStop(1.0, "rgba(0,0,0,0)");
            ctx.fillStyle = sGrad;
            ctx.beginPath();
            ctx.arc(0, 0, rx, 0, Math.PI * 2);
            ctx.fill();
            ctx.restore();
        }
    }

    // 2. Smooth 2.5D-shaded body silhouettes (Front & Back)
    const bodySpecs = [
        { shape: geom.bodyFront, cx: _TM2D_CX_FRONT, isBack: false },
        { shape: geom.bodyBack, cx: _TM2D_CX_BACK, isBack: true }
    ];
    for (let bi = 0; bi < bodySpecs.length; ++bi) {
        const bs = bodySpecs[bi];
        const sh = bs.shape;
        _traceSmoothShape(ctx, sh, ox, oy, scale);
        if (typeof ctx.createLinearGradient === "function") {
            const bGrad = ctx.createLinearGradient(
                ox + sh.minX * scale, oy + sh.minY * scale,
                ox + sh.maxX * scale, oy + sh.maxY * scale
            );
            bGrad.addColorStop(0.0, _tmRgba(bodyLit, 0.98));
            bGrad.addColorStop(0.48, _tmRgba(bodyBase, 0.98));
            bGrad.addColorStop(1.0, _tmRgba(bodyShade, 0.98));
            ctx.fillStyle = bGrad;
        } else {
            ctx.fillStyle = _tmRgba(bodyBase, 0.98);
        }
        ctx.fill();

        ctx.lineWidth = Math.max(1.0, 1.05 * scale);
        ctx.strokeStyle = _tmRgba(bodyOutline, isDark ? 0.62 : 0.56);
        ctx.stroke();

        _paintAnatomicalLandmarks(
            ctx,
            bs.cx,
            bs.isBack,
            geom.gender === "female",
            ox,
            oy,
            scale,
            _tmRgba(bodyOutline, isDark ? 0.34 : 0.30),
            isDark ? "rgba(8,12,18,0.28)" : "rgba(24,32,46,0.14)"
        );
    }

    // Helper to render one muscle lobe with 2.5D volume, optional spotlight & striations
    function paintMuscleLobe(entry, role, isHovered, isSelected) {
        const sh = entry.shape;
        const x0 = ox + sh.minX * scale;
        const y0 = oy + sh.minY * scale;
        const x1 = ox + sh.maxX * scale;
        const y1 = oy + sh.maxY * scale;

        if (role === "inactive" && !isHovered && !isSelected) {
            _traceSmoothShape(ctx, sh, ox, oy, scale);
            if (typeof ctx.createLinearGradient === "function") {
                const iGrad = ctx.createLinearGradient(x0, y0, x1, y1);
                iGrad.addColorStop(0.0, _tmRgba(inactiveLit, 0.84));
                iGrad.addColorStop(0.55, _tmRgba(inactiveBase, 0.80));
                iGrad.addColorStop(1.0, _tmRgba(inactiveShade, 0.82));
                ctx.fillStyle = iGrad;
            } else {
                ctx.fillStyle = _tmRgba(inactiveBase, 0.80);
            }
            ctx.fill();
            ctx.lineWidth = Math.max(0.55, 0.48 * scale);
            ctx.strokeStyle = inactiveStroke;
            ctx.stroke();
            return;
        }

        const baseRgb = role === "primary"
            ? colPrimary
            : (role === "secondary" ? colSecondary : _tmMix(inactiveBase, colPrimary, 0.36));

        // Soft spotlight halo for active/selected/hovered muscles
        if (typeof ctx.createRadialGradient === "function") {
            const mcx = ox + sh.cx * scale;
            const mcy = oy + sh.cy * scale;
            const span = Math.max(x1 - x0, y1 - y0, 10.0 * scale);
            const rad = Math.max(8.0, span * (role === "primary" ? 0.72 : 0.64));
            const hGrad = ctx.createRadialGradient(mcx, mcy, rad * 0.06, mcx, mcy, rad);
            const haloPeak = isHovered ? 0.24 : (role === "primary" ? 0.16 : 0.13);
            hGrad.addColorStop(0.0, _tmRgba(baseRgb, haloPeak));
            hGrad.addColorStop(0.55, _tmRgba(baseRgb, haloPeak * 0.30));
            hGrad.addColorStop(1.0, "rgba(0,0,0,0)");
            ctx.fillStyle = hGrad;
            ctx.beginPath();
            ctx.arc(mcx, mcy, rad, 0, Math.PI * 2);
            ctx.fill();
        }

        // 2.5D directional muscle-belly volume gradient
        const litRgb = _tmMix(baseRgb, whiteRgb, isHovered ? 0.30 : (isDark ? 0.20 : 0.24));
        const deepRgb = _tmMix(baseRgb, darkRgb, isDark ? 0.30 : 0.24);
        const fillAlpha = role === "primary"
            ? (isHovered ? 0.96 : 0.90)
            : (role === "secondary" ? (isHovered ? 0.90 : 0.80) : 0.68);

        _traceSmoothShape(ctx, sh, ox, oy, scale);
        if (typeof ctx.createLinearGradient === "function") {
            const mGrad = ctx.createLinearGradient(x0, y0, x1, y1);
            mGrad.addColorStop(0.0, _tmRgba(litRgb, fillAlpha));
            mGrad.addColorStop(0.46, _tmRgba(baseRgb, fillAlpha));
            mGrad.addColorStop(1.0, _tmRgba(deepRgb, fillAlpha));
            ctx.fillStyle = mGrad;
        } else {
            ctx.fillStyle = _tmRgba(baseRgb, fillAlpha);
        }
        ctx.fill();

        // Subtle directional anatomical fiber striations clipped inside the active muscle belly
        _paintMuscleStriations(
            ctx,
            sh,
            ox,
            oy,
            scale,
            _tmRgba(whiteRgb, isDark ? 0.16 : 0.20),
            _tmRgba(darkRgb, isDark ? 0.18 : 0.14)
        );

        // Crisp anatomical contour seam + luminous rim when active/hovered/selected
        _traceSmoothShape(ctx, sh, ox, oy, scale);
        ctx.lineWidth = Math.max(0.75, 0.65 * scale);
        ctx.strokeStyle = isDark ? "rgba(8,12,18,0.44)" : "rgba(18,24,36,0.24)";
        ctx.stroke();

        if (isHovered || isSelected) {
            ctx.lineWidth = Math.max(1.5, 1.35 * scale);
            ctx.strokeStyle = _tmRgba(
                isHovered ? _tmMix(baseRgb, whiteRgb, 0.55) : _tmMix(colPrimary, whiteRgb, 0.35),
                0.95
            );
            ctx.stroke();
        } else {
            ctx.lineWidth = Math.max(0.55, 0.45 * scale);
            ctx.strokeStyle = _tmRgba(litRgb, role === "primary" ? 0.42 : 0.34);
            ctx.stroke();
        }
    }

    // 3. Layered passes: inactive -> secondary -> primary -> hovered/selected on top
    const mList = geom.muscles;
    for (let i = 0; i < mList.length; ++i) {
        const m = mList[i];
        const mk = m.muscleKey;
        if (!roles.primarySet[mk] && !roles.secondarySet[mk] && mk !== hoveredKey && mk !== selectedKey)
            paintMuscleLobe(m, "inactive", false, false);
    }
    for (let i = 0; i < mList.length; ++i) {
        const m = mList[i];
        const mk = m.muscleKey;
        if (roles.secondarySet[mk] && mk !== hoveredKey && mk !== selectedKey)
            paintMuscleLobe(m, "secondary", false, false);
    }
    for (let i = 0; i < mList.length; ++i) {
        const m = mList[i];
        const mk = m.muscleKey;
        if (roles.primarySet[mk] && mk !== hoveredKey && mk !== selectedKey)
            paintMuscleLobe(m, "primary", false, false);
    }
    if (selectedKey && selectedKey !== hoveredKey) {
        for (let i = 0; i < mList.length; ++i) {
            const m = mList[i];
            if (m.muscleKey === selectedKey) {
                const r = roles.primarySet[selectedKey] ? "primary" : (roles.secondarySet[selectedKey] ? "secondary" : "inactive");
                paintMuscleLobe(m, r, false, true);
            }
        }
    }
    if (hoveredKey) {
        for (let i = 0; i < mList.length; ++i) {
            const m = mList[i];
            if (m.muscleKey === hoveredKey) {
                const r = roles.primarySet[hoveredKey] ? "primary" : (roles.secondarySet[hoveredKey] ? "secondary" : "inactive");
                paintMuscleLobe(m, r, true, hoveredKey === selectedKey);
            }
        }
    }

    // 4. Clean rounded FRONT / BACK pill badges underneath each figure
    const pillW = Math.max(28.0, Math.min(82.0, 44.0 * scale));
    const pillH = Math.max(9.0, Math.min(18.0, 13.5 * scale));
    const pillMinY = oy + 195.2 * scale;
    const pillMaxY = Math.max(pillMinY, height - pillH - 2.0);
    const pillY = _tmClamp(oy + 205.5 * scale - pillH * 0.5, pillMinY, pillMaxY);
    const pillBg = _tmMix(colSurface, colText, isDark ? 0.08 : 0.06);
    const pillStroke = _tmMix(colBorder, colText, isDark ? 0.16 : 0.12);
    const fontPx = Math.max(7, Math.min(12, Math.round(7.6 * scale)));
    const labels = [
        { cx: _TM2D_CX_FRONT, text: "FRONT" },
        { cx: _TM2D_CX_BACK, text: "BACK" }
    ];
    ctx.font = "600 " + fontPx + "px sans-serif";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    for (let li = 0; li < labels.length; ++li) {
        const lx = ox + labels[li].cx * scale;
        const px = lx - pillW * 0.5;
        _paintRoundedPill(ctx, px, pillY, pillW, pillH, pillH * 0.5);
        ctx.fillStyle = _tmRgba(pillBg, 0.92);
        ctx.fill();
        ctx.lineWidth = 1.0;
        ctx.strokeStyle = _tmRgba(pillStroke, isDark ? 0.50 : 0.36);
        ctx.stroke();

        ctx.fillStyle = _tmRgba(colSubtext, 0.95);
        ctx.fillText(labels[li].text, lx, pillY + pillH * 0.5 + 0.5);
    }

    ctx.restore();
    return { layout: lay, gender: geom.gender };
}



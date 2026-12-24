// AGPL v3. Read only numeric profile fields and categorical selectors.
#include "A1Inputs.hpp"
#include "LocalesUtils.hpp"
#include <iostream>
#include <stdexcept>

int main(int argc, char **argv)
{
    try {
        if (argc == 1) {
            for (auto text : {"", "0,20", "1.75mm", "nan", "inf", "1e999", "++1", "15%"}) {
                double value = 7;
                if (Slic3r::try_parse_double_decimal_point(text, value) || value != 7) return 1;
            }
            for (double value : {.075, .2, .4, .98, 1.75, 21., 65., 220.}) {
                const auto text = Slic3r::float_to_string_decimal_point(value, -1, true);
                double back = 0;
                if (!Slic3r::try_parse_double_decimal_point(text, back) || back != value) return 1;
            }
            return 0;
        }
        iPadOrca::Settings settings;
        for (int i = 1; i < argc; ++i) {
            const std::string arg(argv[i]);
            const auto split = arg.find('=');
            if (split == std::string::npos ||
                !settings.emplace(arg.substr(0, split), arg.substr(split + 1)).second) return 2;
        }
        const auto profile = iPadOrca::read_a1_inputs(settings);
        if (profile.height != .2 || profile.first_height != .2 || profile.density_fraction != .15 ||
            profile.nozzle_first != 220 || profile.nozzle_rest != 220) return 2;
        std::cout << "Native A1 reference passed, density " << profile.density_fraction
                  << ", PEI " << profile.bed_first << "/" << profile.bed_rest << " C\n";
        return 0;
    } catch (const std::logic_error &error) {
        std::cerr << error.what() << '\n';
        return 2;
    }
}

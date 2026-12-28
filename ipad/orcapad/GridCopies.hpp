// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. See ../AUTHORS.md. Included beside OrcaPad's instance commands.
//
// Adapt OrcaSlicer Model::duplicate_objects_grid to one selected instance.
// Do not clear existing instances or discard the template's transformation.
orca_result ipad_orca_grid_copies(orca_plater *plater, orca_presets *presets,
                                  orca_object_id object_id, orca_instance_id instance_id,
                                  int32_t columns, int32_t rows, double gap_x, double gap_y,
                                  uint8_t center, orca_revision *out_revision) {
    ORCAPAD_BEGIN("ipad_orca_grid_copies")
    if (!presets || columns < -100 || columns > 100 || rows < -100 || rows > 100 ||
        std::abs(columns * rows) < 2 || std::abs(columns * rows) > 100 || center > 1 ||
        !std::isfinite(gap_x) || !std::isfinite(gap_y) ||
        gap_x < 0.1 || gap_y < 0.1 || gap_x > 1000 || gap_y > 1000)
        return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                            "Choose 2 to 100 positions and gaps from 0.1 to 1000 mm.");
    return orcapad_guard(operation, [&]() -> orca_result {
        using namespace Slic3r;
        ModelObject *object = plater_obj(plater, object_id);
        ModelInstance *seed = object ? plater_instance(object, instance_id) : nullptr;
        if (!seed || !seed->printable || object->instances.size() + std::abs(columns * rows) - 1 > 1000)
            return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                "Select a printable instance. Maximum 1000 instances per object.");
        const int plate = orcapad_instance_plate(*plater, object_id, instance_id, orcapad_instance_box(*seed));
        if (plate < 0 || plate != plater->current_plate || plater->plates[plate].locked)
            return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                "Select an instance on the current unlocked plate.");
        const auto config = orcapad_arrange_config(presets);
        const auto *area = config.option<ConfigOptionPoints>("printable_area");
        if (!area || area->values.size() < 3)
            return orcapad_fail(ORCA_STATUS_INVALID_CONFIGURATION, operation, "Missing printable area.");
        const Polygon printable = Polygon::new_scale(area->values);
        const auto keepouts = get_bed_excluded_regions(config);
        const auto bed = orcapad_plate_box(*plater, plate);
        const Vec3d shift = bed.min - orcapad_plate_origin(*plater, 0);
        const auto bounds = object->instance_bounding_box(*seed);
        const Vec3d size = bounds.size();
        if (!size.allFinite() || size.x() <= 0 || size.y() <= 0 ||
            bounds.min.z() < -0.001 || bounds.max.z() > bed.max.z() + 0.001)
            return orcapad_fail(ORCA_STATUS_INVALID_MODEL, operation, "Check model size and height.");
        const double dx = (size.x() + gap_x) * (columns < 0 ? -1 : 1);
        const double dy = (size.y() + gap_y) * (rows < 0 ? -1 : 1);
        Vec3d start = Vec3d::Zero();
        if (center) {
            start = bed.center() - bounds.center();
            start.x() -= dx * (std::abs(columns) - 1) / 2;
            start.y() -= dy * (std::abs(rows) - 1) / 2;
            start.z() = 0;
        }
        // Cache conservative obstacles once. Include hidden and non-printable
        // instances so an edit cannot silently place a copy over another part.
        std::vector<BoundingBoxf3> fixed;
        for (auto *other : plater->model.objects)
            for (auto *instance : other->instances)
                if (instance != seed)
                    fixed.push_back(orcapad_instance_box(*instance));
        std::vector<Vec3d> offsets;
        for (int y = 0; y < std::abs(rows); ++y) {
            for (int x = 0; x < std::abs(columns); ++x) {
                const Vec3d delta = start + Vec3d(x * dx, y * dy, 0);
                const Vec3d lo = bounds.min + delta, hi = bounds.max + delta;
                if (lo.x() < bed.min.x() || lo.y() < bed.min.y() ||
                    hi.x() > bed.max.x() || hi.y() > bed.max.y())
                    return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                        "Grid extends beyond the plate. Reduce the count or change placement.");
                const Vec3d a = lo - shift, b = hi - shift;
                const Polygon cell = Polygon::new_scale({{a.x(), a.y()}, {b.x(), a.y()},
                                                          {b.x(), b.y()}, {a.x(), b.y()}});
                if (!diff(cell, printable).empty())
                    return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                        "Grid crosses the printable outline.");
                for (const auto &zone : keepouts)
                    if ((!zone.has_z_range || (hi.z() >= zone.z_min && lo.z() <= zone.z_max)) &&
                        !intersection(cell, zone.polygon).empty())
                        return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                            "Grid intersects a printer exclusion zone.");
                for (const auto &box : fixed)
                    if (hi.x() >= box.min.x() && lo.x() <= box.max.x() &&
                        hi.y() >= box.min.y() && lo.y() <= box.max.y())
                        return orcapad_fail(ORCA_STATUS_INVALID_ARGUMENT, operation,
                                            "Grid overlaps another instance. Move it or change the grid.");
                offsets.push_back(seed->get_offset() + delta);
            }
        }
        if (!orcapad_revision_available(*plater))
            return orcapad_fail(ORCA_STATUS_INTERNAL_INVARIANT, operation, "Document revision exhausted.");
        OrcapadMutation mutation(*plater, "Grid copies");
        for (size_t i = 1; i < offsets.size(); ++i) {
            ModelInstance *copy = object->add_instance(*seed);
            if (!copy)
                return orcapad_fail(ORCA_STATUS_ENGINE_FAILURE, operation, "Could not add an instance.");
            copy->set_offset(offsets[i]);
        }
        if (center) seed->set_offset(offsets.front());
        object->invalidate_bounding_box();
        *out_revision = mutation.commit();
        return orcapad_ok();
    });
}

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.openapi.generator)
}

java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

kotlin {
    jvmToolchain(21)
}

sourceSets {
    main {
        kotlin.srcDir("src/generated/kotlin")
    }
}

openApiGenerate {
    generatorName.set("kotlin")
    inputSpec.set(layout.projectDirectory.file("openapi/openapi.json").asFile.absolutePath)
    outputDir.set(layout.buildDirectory.dir("openapi-tmp").get().asFile.absolutePath)
    packageName.set("com.mtirao.personalfinancial.api")
    apiPackage.set("com.mtirao.personalfinancial.api.apis")
    modelPackage.set("com.mtirao.personalfinancial.api.models")
    library.set("jvm-retrofit2")
    configOptions.set(
        mapOf(
            "serializationLibrary" to "kotlinx_serialization",
            "useCoroutines" to "true",
            "dateLibrary" to "string",
            "enumPropertyNaming" to "camelCase",
            "omitGradleWrapper" to "true",
        )
    )
    typeMappings.set(
        mapOf(
            "number" to "kotlin.Double",
            "decimal" to "kotlin.Double",
            "BigDecimal" to "kotlin.Double",
            "date" to "kotlin.String",
            "date-time" to "kotlin.String",
            "UUID" to "kotlin.String",
            "AnyType" to "JsonElement",
            "object" to "JsonElement",
        )
    )
    importMappings.set(
        mapOf(
            "BigDecimal" to "kotlin.Double",
            "java.math.BigDecimal" to "kotlin.Double",
            "JsonElement" to "kotlinx.serialization.json.JsonElement",
        )
    )
    generateApiTests.set(false)
    generateModelTests.set(false)
    generateApiDocumentation.set(false)
    generateModelDocumentation.set(false)
}

tasks.register<Sync>("syncGeneratedApi") {
    dependsOn("openApiGenerate")
    from(layout.buildDirectory.dir("openapi-tmp/src/main/kotlin"))
    into(layout.projectDirectory.dir("src/generated/kotlin"))
}

dependencies {
    api(libs.kotlinx.coroutines.core)
    api(libs.kotlinx.serialization.json)
    api(libs.retrofit)
    api(libs.retrofit.kotlinx.serialization)
    api(libs.retrofit.scalars)
    api(libs.okhttp)
    api(libs.okhttp.logging)

    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.okhttp.mockwebserver)
}
